"""Integration tests run against an isolated Redis instance when configured."""

import base64
import json
import os
import subprocess
import sys
import threading
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest.mock import patch
from secrets import token_urlsafe

from cryptography.fernet import Fernet
from fastapi.testclient import TestClient

from backend import app as gateway, password_auth, redis_jobs, speech


REDIS_TEST_URL = os.getenv("SYPHA_TEST_REDIS_URL")
CLIP = b"\x00\x00\x00\x20ftyp" + b"M4A " * 4


@unittest.skipUnless(REDIS_TEST_URL, "Set SYPHA_TEST_REDIS_URL to an isolated Redis database.")
class RedisJobsTest(unittest.TestCase):
    def setUp(self):
        token = password_auth.GUEST_TOKEN_PREFIX + token_urlsafe(32)
        self.owner = password_auth.guest_principal(token).owner
        self.enterContext(patch.dict(os.environ, {
            redis_jobs.REDIS_URL: REDIS_TEST_URL,
            redis_jobs.JOB_KEY: Fernet.generate_key().decode(),
        }))
        self.redis = redis_jobs.connection(REDIS_TEST_URL)
        self.addCleanup(self.redis.delete, redis_jobs.address("rate", self.owner))
        self.addCleanup(redis_jobs.clear_owner, self.owner)
        self.addCleanup(self.redis.delete, redis_jobs.address("rate", "guest-source:testclient"))
        self.client = self.enterContext(TestClient(gateway.app, headers={"Authorization": f"Bearer {token}"}))

    def test_shared_rate_window_is_atomic_and_expires(self):
        with ThreadPoolExecutor(max_workers=12) as pool:
            admitted = list(pool.map(redis_jobs.admit, [self.owner] * 24))
        self.assertEqual(sum(admitted), 10)
        self.assertIn(self.redis.ttl(redis_jobs.address("rate", self.owner)), range(1, 61))

    def test_account_deletion_removes_waiting_job(self):
        fixture = speech.TranscribeRequest(audio=base64.b64encode(CLIP).decode())
        job = redis_jobs.enqueue(fixture, self.owner)
        self.assertTrue(self.redis.exists(job.key))
        deletion = self.client.post("/v1/privacy/delete", json={"confirmed": True})
        self.assertEqual(deletion.status_code, 200)
        self.assertFalse(self.redis.exists(job.key))
        self.assertFalse(self.redis.lrange("rq:queue:sypha-speech", 0, -1))

    def test_gateway_worker_round_trip_keeps_clip_and_result_encrypted(self):
        recognizer = self.enterContext(ThreadingHTTPServer(("127.0.0.1", 0), FixtureRecognizer))
        thread = threading.Thread(target=recognizer.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(recognizer.shutdown)
        self.enterContext(patch.dict(os.environ, {
            "SYPHA_STT_URL": f"http://127.0.0.1:{recognizer.server_port}/transcribe",
            "SYPHA_STT_MODEL": "qa-model",
        }))
        audio = base64.b64encode(CLIP).decode()
        with ThreadPoolExecutor(max_workers=1) as pool:
            pending = pool.submit(self.client.post, "/v1/transcribe", json={"audio": audio})
            for _ in range(80):
                identifiers = self.redis.smembers(redis_jobs.address("speech", self.owner))
                if identifiers:
                    break
                time.sleep(0.05)
            else:
                self.fail("The gateway never enqueued the clip")
            identifier = identifiers.pop().decode()
            job = redis_jobs.Job.fetch(identifier, connection=self.redis, serializer=redis_jobs.JSONSerializer)
            self.assertEqual(job.description, "Sypha speech clip")
            self.assertNotIn(audio, job.args[0])
            payload = json.loads(redis_jobs.cipher().decrypt(job.args[0].encode()))
            self.assertEqual(payload["audio"], audio)

            worker = subprocess.Popen(
                [sys.executable, "-m", "backend.redis_jobs"],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
            try:
                result = pending.result(timeout=25)
                self.assertEqual(result.status_code, 200, result.text)
                self.assertEqual(result.json(), {"text": "Speech worker fixture.", "language": "en"})
                self.assertFalse(self.redis.exists(job.key, redis_jobs.Result.get_key(identifier)))
            finally:
                worker.terminate()
                worker.communicate(timeout=8)


class FixtureRecognizer(BaseHTTPRequestHandler):
    def do_POST(self):
        contents = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path != "/transcribe" or CLIP not in contents:
            self.send_error(400)
            return
        output = json.dumps({"text": "Speech worker fixture.", "language": "en"}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(output)))
        self.end_headers()
        self.wfile.write(output)

    def log_message(self, _format, *_args):
        pass

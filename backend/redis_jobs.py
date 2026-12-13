"""Shared cloud admission and encrypted clip transcription jobs."""

import asyncio
import hashlib
import json
import os
from functools import lru_cache
from time import time
from uuid import uuid4

from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException

from . import speech

try:
    from redis import Redis
    from redis.exceptions import RedisError
    from rq import Queue
    from rq.exceptions import InvalidJobOperation, NoSuchJobError
    from rq.job import Job
    from rq.results import Result
    from rq.serializers import JSONSerializer
except ImportError:  # The local gateway can run without Redis services.
    Redis = None


QUEUE = "sypha-speech"
REDIS_URL = "SYPHA_REDIS_URL"
JOB_KEY = "SYPHA_SPEECH_JOB_ENCRYPTION_KEY"
SLIDING_WINDOW = """
local clock = redis.call('TIME')
local now = tonumber(clock[1]) * 1000000 + tonumber(clock[2])
redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - 60000000)
if redis.call('ZCARD', KEYS[1]) >= tonumber(ARGV[2]) then
    return 0
end
redis.call('ZADD', KEYS[1], now, ARGV[1])
redis.call('EXPIRE', KEYS[1], 60)
return 1
"""


def enabled():
    return bool(os.getenv(REDIS_URL))


@lru_cache(maxsize=1)
def connection(url):
    if Redis is None:
        raise HTTPException(503, "Install the Redis job dependencies.")
    return Redis.from_url(url, socket_connect_timeout=3, socket_timeout=5)


def cipher():
    try:
        return Fernet(os.getenv(JOB_KEY, "").encode())
    except ValueError:
        raise HTTPException(503, "Speech job encryption is not configured.") from None


def check():
    if enabled():
        cipher()
        try:
            connection(os.environ[REDIS_URL]).ping()
        except RedisError:
            raise RuntimeError("The configured Redis server is unavailable.") from None


def address(kind, owner):
    digest = hashlib.sha256(owner.encode()).hexdigest()
    return f"sypha:{kind}:{digest}"


def admit(owner, limit=10):
    client = connection(os.environ[REDIS_URL])
    try:
        return bool(client.eval(SLIDING_WINDOW, 1, address("rate", owner), uuid4().hex, limit))
    except RedisError:
        raise HTTPException(503, "Cloud admission is temporarily unavailable.") from None


def enqueue(payload, owner):
    client = connection(os.environ[REDIS_URL])
    queue = Queue(QUEUE, connection=client, serializer=JSONSerializer)
    expires = time() + 80
    contents = cipher().encrypt(payload.model_dump_json().encode()).decode("ascii")
    owner_jobs = address("speech", owner)
    try:
        with client.lock("sypha:speech:enqueue", timeout=10, blocking_timeout=3):
            if queue.count >= 16:
                raise HTTPException(429, "The speech queue is full.", headers={"Retry-After": "5"})
            with client.pipeline() as pipe:
                job = queue.enqueue_call(
                    process_clip, args=(contents, expires), description="Sypha speech clip",
                    timeout=80, ttl=15, result_ttl=60, failure_ttl=60,
                    pipeline=pipe,
                )
                pipe.sadd(owner_jobs, job.id)
                pipe.expire(owner_jobs, 180)
                pipe.execute()
        return job
    except RedisError:
        raise HTTPException(503, "The speech queue is temporarily unavailable.") from None


def process_clip(contents, expires):
    """RQ entry point. Only authenticated ciphertext and its deadline cross Redis."""
    envelope = cipher()
    payload = speech.TranscribeRequest.model_validate_json(envelope.decrypt(contents.encode("ascii")))

    async def recognize():
        async with asyncio.timeout(max(0, expires - time())):
            return await speech.recognize(payload, speech.audio_bytes(payload))

    try:
        if expires <= time():
            raise TimeoutError()
        outcome = {"result": asyncio.run(recognize())}
    except TimeoutError:
        outcome = {"status": 504, "detail": "Transcription did not finish. Try a shorter clip."}
    except HTTPException as error:
        outcome = {"status": error.status_code, "detail": error.detail}
    return envelope.encrypt(json.dumps(outcome).encode()).decode("ascii")


def take_result(job, owner):
    state = job.get_status()
    if state in {"queued", "started"}:
        return None
    result = job.return_value(refresh=True) if state == "finished" else None
    with job.connection.pipeline() as pipe:
        job.delete(pipeline=pipe)
        pipe.delete(Result.get_key(job.id))
        pipe.srem(address("speech", owner), job.id)
        pipe.execute()
    if not isinstance(result, str):
        raise HTTPException(502, "The speech worker could not complete this clip.")
    try:
        return json.loads(cipher().decrypt(result.encode("ascii")))
    except (InvalidToken, ValueError):
        raise HTTPException(502, "The speech worker returned an invalid result.") from None


async def transcribe(payload, owner):
    job = await asyncio.to_thread(enqueue, payload, owner)
    try:
        async with asyncio.timeout(80):
            while (outcome := await asyncio.to_thread(take_result, job, owner)) is None:
                await asyncio.sleep(0.4)
    except TimeoutError:
        raise HTTPException(504, "Transcription did not finish. Try a shorter clip.") from None
    except (InvalidJobOperation, NoSuchJobError):
        raise HTTPException(503, "The speech job expired. Try again shortly.") from None
    except RedisError:
        raise HTTPException(503, "The speech queue is temporarily unavailable.") from None
    if "status" in outcome:
        raise HTTPException(outcome["status"], outcome["detail"])
    return outcome["result"]


def clear_owner(owner):
    if not enabled():
        return
    client = connection(os.environ[REDIS_URL])
    owner_jobs = address("speech", owner)
    try:
        with client.lock("sypha:speech:enqueue", timeout=10, blocking_timeout=3):
            for identifier in client.smembers(owner_jobs):
                try:
                    job = Job.fetch(identifier.decode("ascii"), connection=client, serializer=JSONSerializer)
                    if job.get_status() != "started":
                        with client.pipeline() as pipe:
                            job.delete(pipeline=pipe)
                            pipe.delete(Result.get_key(job.id))
                            pipe.execute()
                except (NoSuchJobError, InvalidJobOperation):
                    pass
            client.delete(owner_jobs)
    except RedisError:
        raise HTTPException(503, "The speech queue is temporarily unavailable.") from None


def main():
    if not enabled():
        raise SystemExit(f"Set {REDIS_URL} before starting the speech worker.")
    check()
    from rq import SimpleWorker, Worker

    client = Redis.from_url(os.environ[REDIS_URL], socket_connect_timeout=3)
    worker = SimpleWorker if os.name == "nt" else Worker
    try:
        worker([QUEUE], connection=client, serializer=JSONSerializer).work()
    finally:
        client.close()


if __name__ == "__main__":
    main()

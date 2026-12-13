"""Exercise the gateway and speech provider over real loopback WebSockets."""

import asyncio
import base64
import json
import os
import socket
import unittest
from contextlib import asynccontextmanager
from secrets import token_urlsafe
from unittest.mock import patch

import httpx

from backend import app as gateway


@unittest.skipUnless(os.getenv("SYPHA_TEST_REALTIME"), "Set SYPHA_TEST_REALTIME to run loopback WebSocket tests.")
class RealtimeTest(unittest.IsolatedAsyncioTestCase):
    @asynccontextmanager
    async def server(self, provider):
        import uvicorn
        from websockets.asyncio.server import serve

        http = httpx.AsyncClient

        def identity(request):
            if request.headers.get("authorization") != "Bearer session-fixture":
                return httpx.Response(401)
            return httpx.Response(200, json={"sub": "live-fixture"})

        async with serve(provider, "127.0.0.1", 0) as upstream:
            port = upstream.sockets[0].getsockname()[1]
            with patch.dict(os.environ, {
                "OIDC_USERINFO_URL": "https://identity.example.test/me",
                "SYPHA_ALLOWED_SUBJECTS": "live-fixture",
                "SYPHA_REALTIME_URL": f"ws://127.0.0.1:{port}/realtime",
                "SYPHA_REALTIME_API_KEY": "speech-provider-fixture",
            }), patch.object(gateway.httpx, "AsyncClient",
                             side_effect=lambda **kwargs: http(transport=httpx.MockTransport(identity), **kwargs)):
                gateway.recent.clear()
                with socket.create_server(("127.0.0.1", 0)) as listener:
                    listener.setblocking(False)
                    server = uvicorn.Server(uvicorn.Config(
                        gateway.app, log_level="critical", ws="websockets-sansio",
                        ws_max_size=32_768, timeout_graceful_shutdown=3,
                    ))
                    task = asyncio.create_task(server.serve(sockets=[listener]))
                    try:
                        async with asyncio.timeout(5):
                            while not server.started:
                                if task.done():
                                    task.result()
                                    self.fail("The gateway exited before startup.")
                                await asyncio.sleep(0.01)
                        yield f"ws://127.0.0.1:{listener.getsockname()[1]}/v1/transcribe/live"
                    finally:
                        server.should_exit = True
                        await asyncio.wait_for(task, 10)

    async def test_guest_stream_returns_partial_before_stop_and_final_after_commit(self):
        from websockets.asyncio.client import connect
        from websockets.exceptions import InvalidStatus

        seen = []
        pcm = b"\x00\x01" * 2500

        async def provider(channel):
            seen.append(channel.request.headers["authorization"])
            config = json.loads(await channel.recv())
            seen.append(config["session"]["audio"]["input"])
            await channel.send('{"type":"session.updated"}')
            append = json.loads(await channel.recv())
            seen.append((append["type"], base64.b64decode(append["audio"])))
            await channel.send(json.dumps({
                "type": "conversation.item.input_audio_transcription.delta", "delta": "Live",
            }))
            seen.append(json.loads(await channel.recv())["type"])
            await channel.send(json.dumps({
                "type": "conversation.item.input_audio_transcription.completed",
                "transcript": "Live speech verified.",
            }))

        async with self.server(provider) as url, asyncio.timeout(8):
            with self.assertRaises(InvalidStatus) as denied:
                async with connect(url):
                    self.fail("An unsigned socket connected.")
            self.assertEqual(denied.exception.response.status_code, 401)

            async with connect(url, additional_headers={
                "Authorization": f"Bearer sypha_guest_{token_urlsafe(32)}",
            }) as client:
                await client.send('{"type":"start","language":"en","terms":["Sypha","<invalid>"]}')
                self.assertEqual(json.loads(await client.recv()), {"type": "ready", "max_seconds": 120})
                await client.send(pcm)
                self.assertEqual(json.loads(await client.recv()), {"type": "partial", "text": "Live"})
                await client.send('{"type":"finish"}')
                self.assertEqual(json.loads(await client.recv()), {"type": "final", "text": "Live speech verified."})

        self.assertEqual(seen[0], "Bearer speech-provider-fixture")
        self.assertEqual(seen[1]["format"], {"type": "audio/pcm", "rate": 24000})
        self.assertEqual(seen[1]["transcription"]["keywords"], ["Sypha"])
        self.assertEqual(seen[2], ("input_audio_buffer.append", pcm))
        self.assertEqual(seen[3], "input_audio_buffer.commit")

    async def test_rejects_invalid_frames_and_closes_provider_when_client_leaves(self):
        from websockets.asyncio.client import connect

        disconnected = asyncio.Event()
        connected = asyncio.Event()

        async def provider(channel):
            await channel.recv()
            await channel.send('{"type":"session.updated"}')
            connected.set()
            await channel.wait_closed()
            disconnected.set()

        async with self.server(provider) as url, asyncio.timeout(8):
            headers = {"Authorization": "Bearer session-fixture"}
            async with connect(url, additional_headers=headers) as client:
                await client.send('{"type":"start"}')
                await connected.wait()
                await client.recv()
                await client.send(b"\x01")
                self.assertEqual(json.loads(await client.recv())["type"], "error")
            await disconnected.wait()
            disconnected.clear()
            async with connect(url, additional_headers=headers) as client:
                await client.send('{"type":"start"}')
                await client.recv()
            await disconnected.wait()

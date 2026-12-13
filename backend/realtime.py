"""Authenticated PCM streaming to an OpenAI-compatible transcription session."""

import asyncio
import base64
import json
import os
from typing import Annotated, Literal
from urllib.parse import urlsplit

from fastapi import HTTPException, WebSocket, WebSocketDisconnect
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, ValidationError
from starlette.websockets import WebSocketState

try:
    from websockets.asyncio.client import connect
    from websockets.exceptions import WebSocketException
except ImportError:
    connect = None


SAMPLE_RATE = 24_000
MAX_SECONDS = 120
MAX_BYTES = SAMPLE_RATE * 2 * MAX_SECONDS
FRAME_BYTES = 32_768


class StreamIssue(Exception):
    pass


class Start(BaseModel):
    model_config = ConfigDict(extra="forbid")
    type: Literal["start"]
    language: Annotated[str, StringConstraints(pattern=r"^[a-z]{2,3}(?:-[a-z]{2})?$")] | None = None
    terms: list[Annotated[str, StringConstraints(max_length=100)]] = Field(default_factory=list, max_length=60)


def configuration():
    url = os.getenv("SYPHA_REALTIME_URL", "wss://api.openai.com/v1/realtime?intent=transcription")
    key = os.getenv("SYPHA_REALTIME_API_KEY")
    try:
        parsed = urlsplit(url)
        local = parsed.hostname in {"localhost", "127.0.0.1", "::1"}
        valid = parsed.hostname and not (parsed.username or parsed.password or parsed.fragment)
        if connect and valid and ((parsed.scheme == "wss" and key) or (parsed.scheme == "ws" and local)):
            return url, key
    except ValueError:
        pass
    raise HTTPException(503, "Live transcription is not configured.")


def session_update(options):
    model = os.getenv("SYPHA_REALTIME_MODEL", "gpt-live-transcribe")
    terms = list(dict.fromkeys(word.strip() for word in options.terms
                              if word.strip() and not any(marker in word for marker in "<>\r\n")))
    transcription = {"model": model}
    if model.startswith("gpt-live-transcribe"):
        if terms:
            transcription["keywords"] = terms[:40]
        if options.language:
            transcription["languages"] = [options.language]
    elif terms:
        transcription["prompt"] = "Preferred spellings: " + ", ".join(terms)[:1000]
    return {
        "type": "session.update",
        "session": {"type": "transcription", "audio": {"input": {
            "format": {"type": "audio/pcm", "rate": SAMPLE_RATE},
            "transcription": transcription,
            "turn_detection": None,
        }}},
    }


async def request_options(socket):
    message = await socket.receive()
    if message["type"] == "websocket.disconnect":
        raise WebSocketDisconnect(message.get("code", 1000))
    raw = message.get("text")
    if not isinstance(raw, str) or len(raw) > 8192:
        raise StreamIssue("Send the live transcription settings first.")
    try:
        return Start.model_validate_json(raw)
    except ValidationError:
        raise StreamIssue("Live transcription settings were invalid.") from None


async def upload(socket, provider):
    received = 0
    while True:
        async with asyncio.timeout(15):
            message = await socket.receive()
        if message["type"] == "websocket.disconnect":
            raise WebSocketDisconnect(message.get("code", 1000))
        binary = message.get("bytes")
        if binary is not None:
            if not binary or len(binary) % 2 or len(binary) > FRAME_BYTES or received + len(binary) > MAX_BYTES:
                raise StreamIssue("The live audio stream reached its size limit or contained an invalid frame.")
            received += len(binary)
            await provider.send(json.dumps({
                "type": "input_audio_buffer.append", "audio": base64.b64encode(binary).decode("ascii"),
            }))
        else:
            try:
                command = json.loads(message.get("text", ""))
            except (TypeError, ValueError):
                raise StreamIssue("The live audio command was invalid.") from None
            if command != {"type": "finish"}:
                raise StreamIssue("The live audio command was invalid.")
            if received < SAMPLE_RATE // 5:
                return False
            await provider.send('{"type":"input_audio_buffer.commit"}')
            return True


async def download(socket, provider):
    preview = ""
    async for raw in provider:
        event = json.loads(raw)
        match event.get("type"):
            case "conversation.item.input_audio_transcription.delta":
                delta = event.get("delta")
                if isinstance(delta, str):
                    preview += delta
                    if len(preview) > 24_000:
                        raise StreamIssue("The live transcript reached its text limit.")
                    await socket.send_json({"type": "partial", "text": preview})
            case "conversation.item.input_audio_transcription.completed":
                text = event.get("transcript")
                if not isinstance(text, str) or len(text) > 24_000:
                    raise StreamIssue("The provider returned an invalid transcript.")
                await socket.send_json({"type": "final", "text": text})
                return
            case "error" | "conversation.item.input_audio_transcription.failed":
                raise StreamIssue("The speech provider could not finish the live transcription.")
    raise StreamIssue("The speech provider disconnected.")


async def relay(socket, provider):
    tasks = sending, receiving = (
        asyncio.create_task(upload(socket, provider)),
        asyncio.create_task(download(socket, provider)),
    )
    try:
        done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        if sending in done:
            if sending.result():
                await asyncio.wait_for(receiving, 12)
            else:
                await socket.send_json({"type": "final", "text": ""})
        else:
            receiving.result()
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


async def serve(socket: WebSocket, url, key):
    class DirectConnection(connect):
        def process_redirect(self, error):
            return error

    await socket.accept()
    try:
        async with asyncio.timeout(MAX_SECONDS + 20):
            async with asyncio.timeout(5):
                start = await request_options(socket)
            headers = {"Authorization": f"Bearer {key}"} if key else {}
            async with DirectConnection(
                url, additional_headers=headers, open_timeout=6, close_timeout=2,
                max_size=262_144, max_queue=4, compression=None, proxy=None,
            ) as provider:
                await provider.send(json.dumps(session_update(start)))
                async with asyncio.timeout(6):
                    async for reply in provider:
                        event = json.loads(reply)
                        if event.get("type") == "session.updated":
                            break
                        if event.get("type") == "error":
                            raise StreamIssue("The speech provider rejected the live session.")
                    else:
                        raise StreamIssue("The speech provider disconnected.")
                await socket.send_json({"type": "ready", "max_seconds": MAX_SECONDS})
                async with asyncio.timeout(MAX_SECONDS + 12):
                    await relay(socket, provider)
    except WebSocketDisconnect:
        return
    except (TimeoutError, WebSocketException, OSError, ValueError, AttributeError, StreamIssue) as error:
        if socket.client_state == WebSocketState.CONNECTED and socket.application_state == WebSocketState.CONNECTED:
            message = str(error) if isinstance(error, StreamIssue) else "Live transcription ended. Your last preview is available."
            await socket.send_json({"type": "error", "message": message})
    finally:
        if socket.client_state == WebSocketState.CONNECTED and socket.application_state == WebSocketState.CONNECTED:
            await socket.close()

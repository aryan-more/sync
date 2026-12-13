"""Clip transcription shared by the gateway and speech worker."""
import asyncio
import base64
import binascii
import os
from typing import Annotated, Literal
from urllib.parse import urlsplit

import httpx
from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field, StringConstraints

from .config import configured_url


class TranscribeRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    audio: Annotated[str, StringConstraints(min_length=16, max_length=8000000)]
    quality: Literal["standard", "fast", "accurate", "speakers"] = "standard"
    format: Literal["m4a", "mp3", "wav"] = "m4a"
    meeting: bool = False
    preserve_mixed: bool = True
    hinglish: bool = False
    terms: list[Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=100)]] = Field(
        default_factory=list, max_length=60
    )


def audio_bytes(payload: TranscribeRequest) -> bytes:
    try:
        content = base64.b64decode(payload.audio, validate=True)
    except binascii.Error:
        raise HTTPException(422, "Invalid audio encoding.") from None
    valid_format = {
        "m4a": content[4:8] == b"ftyp",
        "mp3": content.startswith(b"ID3") or (len(content) > 1 and content[0] == 255 and content[1] & 224 == 224),
        "wav": content.startswith(b"RIFF") and content[8:12] == b"WAVE",
    }
    if not 16 <= len(content) <= (6_000_000 if payload.meeting else 2_000_000) or not valid_format[payload.format]:
        raise HTTPException(422, "Expected a supported audio segment.")
    return content


async def recognize(payload: TranscribeRequest, content: bytes):
    endpoint = configured_url("SYPHA_STT_URL", allow_loopback=True)
    model = os.getenv("SYPHA_STT_MODEL", "")
    output_format = os.getenv("SYPHA_STT_RESPONSE_FORMAT", "verbose_json")
    if payload.quality in {"fast", "accurate"}:
        prefix = f"SYPHA_STT_{payload.quality.upper()}"
        if chosen := os.getenv(f"{prefix}_MODEL"):
            model = chosen
            output_format = os.getenv(f"{prefix}_FORMAT", "json")
    diarized = bool(payload.quality == "speakers" and os.getenv("SYPHA_STT_SPEAKER_MODEL"))
    if diarized:
        model = os.environ["SYPHA_STT_SPEAKER_MODEL"]
        output_format = "diarized_json"
    key = os.getenv("SYPHA_STT_API_KEY")
    if not model or (not key and urlsplit(endpoint).hostname not in {"localhost", "127.0.0.1", "::1"}):
        raise HTTPException(503, "Automatic transcription is not configured.")
    prompt = "Transcribe the speech in the spoken language. Use conventional punctuation. Do not translate."
    if payload.preserve_mixed:
        prompt += " Keep code-switching and words in both spoken languages."
    if payload.hinglish:
        prompt += " Use Roman letters for spoken Hindi and preserve English words in Hinglish speech."
    if payload.terms:
        prompt += " Preferred spellings: " + ", ".join(payload.terms)[:1500]
    headers = {"Authorization": f"Bearer {key}"} if key else {}
    form = {"model": model, "response_format": output_format}
    if diarized:
        form["chunking_strategy"] = "auto"
    else:
        form["prompt"] = prompt
    types = {"m4a": "audio/mp4", "wav": "audio/wav", "mp3": "audio/mpeg"}
    try:
        timeout = 75 if payload.meeting else 23
        async with asyncio.timeout(timeout), httpx.AsyncClient(follow_redirects=False, timeout=timeout) as client:
            upstream = await client.post(endpoint, headers=headers, files={
                "file": (f"segment.{payload.format}", content, types[payload.format]),
            }, data=form)
            upstream.raise_for_status()
            result = upstream.json()
            text = result["text"]
            segments = result.get("segments")
            if diarized and isinstance(segments, list) and 0 < len(segments) <= 400:
                lines = []
                for segment in segments:
                    if not isinstance(segment, dict):
                        break
                    speaker, words, start = segment.get("speaker"), segment.get("text"), segment.get("start")
                    if isinstance(speaker, str) and isinstance(words, str) and isinstance(start, (float, int)) and 0 <= start <= 7200:
                        minute, second = divmod(int(start), 60)
                        lines.append(f"[{minute:02}:{second:02}] Speaker {' '.join(speaker.split())[:50]}: {words.strip()}")
                labeled = "\n".join(lines)
                if len(lines) == len(segments) and len(labeled) <= (48000 if payload.meeting else 12000):
                    text = labeled
            if not isinstance(text, str) or len(text) > (48000 if payload.meeting else 12000):
                raise ValueError("Invalid transcript.")
            language = result.get("language")
            if not language and isinstance(result.get("languages"), list):
                codes = [item["code"] for item in result["languages"] if isinstance(item, dict) and isinstance(item.get("code"), str)]
                language = ", ".join(codes)
    except (httpx.HTTPError, TimeoutError, ValueError, KeyError, TypeError, AttributeError):
        raise HTTPException(502, "The recognizer could not transcribe this segment.") from None
    return {"text": text.strip(), "language": language.strip()[:80] if isinstance(language, str) else None}

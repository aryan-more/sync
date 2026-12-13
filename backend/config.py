import os
from urllib.parse import urlsplit

from fastapi import HTTPException


def configured_url(name: str, *, allow_loopback: bool = False) -> str:
    value = os.getenv(name, "")
    url = urlsplit(value)
    if url.hostname and not url.username and not url.password and not url.fragment:
        if url.scheme == "https" or (
            allow_loopback and url.scheme == "http" and url.hostname in {"localhost", "127.0.0.1", "::1"}
        ):
            return value
    raise HTTPException(503, "The service endpoint is not configured.")

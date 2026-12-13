"""Confirmed productivity actions and server-managed OAuth connections."""
import base64
import hashlib
import json
import os
import re
import secrets
import asyncio
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage
from time import time
from urllib.parse import urlencode, urlsplit

import httpx
from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException
from .storage import WORKFLOW_DB, database as storage_database

GOOGLE_AUTHORIZE = "https://accounts.google.com/o/oauth2/v2/auth"
GOOGLE_TOKEN = "https://oauth2.googleapis.com/token"
CONNECTORS = {
    "calendar": (GOOGLE_AUTHORIZE, GOOGLE_TOKEN, "https://www.googleapis.com/auth/calendar.events", {"event"}),
    "tasks": (GOOGLE_AUTHORIZE, GOOGLE_TOKEN, "https://www.googleapis.com/auth/tasks", {"task"}),
    "gmail": (GOOGLE_AUTHORIZE, GOOGLE_TOKEN, "https://www.googleapis.com/auth/gmail.compose", {"email"}),
    "notion": ("https://api.notion.com/v1/oauth/authorize", "https://api.notion.com/v1/oauth/token", "", {"note", "agenda"}),
    "slack": ("https://slack.com/oauth/v2/authorize", "https://slack.com/api/oauth.v2.access", "chat:write", {"message"}),
}
SCHEMA = """
CREATE TABLE IF NOT EXISTS connector_tokens (
  owner TEXT NOT NULL, connector TEXT NOT NULL, token BYTEA NOT NULL,
  PRIMARY KEY(owner, connector)
);
CREATE TABLE IF NOT EXISTS connector_challenges (
  state TEXT PRIMARY KEY, owner TEXT NOT NULL, connector TEXT NOT NULL,
  redirect TEXT NOT NULL, expires BIGINT NOT NULL
);
CREATE TABLE IF NOT EXISTS action_receipts (
  owner TEXT NOT NULL, id TEXT NOT NULL, digest TEXT NOT NULL, status TEXT NOT NULL,
  receipt TEXT, created BIGINT NOT NULL, PRIMARY KEY(owner, id)
);
"""


@contextmanager
def database():
    with storage_database(WORKFLOW_DB) as conn:
        conn.schema(SCHEMA)
        yield conn


def connector_settings():
    try:
        value = json.loads(os.getenv("SYPHA_CONNECTORS", "{}"))
        return {
            provider: (entry["client_id"], entry["client_secret"])
            for provider, entry in value.items()
            if provider in CONNECTORS and entry.get("client_id") and entry.get("client_secret")
        }
    except (TypeError, ValueError, AttributeError, KeyError):
        raise HTTPException(503, "Connector configuration is unavailable.") from None


def cipher():
    try:
        return Fernet(os.environ["SYPHA_CONNECTOR_ENCRYPTION_KEY"])
    except (KeyError, ValueError):
        raise HTTPException(503, "Connector token storage is unavailable.") from None


def state_digest(state):
    return hashlib.sha256(state.encode()).hexdigest()


def authorize_url(owner, provider, redirect):
    config = connector_settings()
    if provider not in config:
        raise HTTPException(422, "This connector is unavailable.")
    cipher()
    nonce = secrets.token_urlsafe(32)
    with database() as conn:
        conn.lock(owner)
        conn.execute("DELETE FROM connector_challenges WHERE expires <= ?", (int(time()),))
        conn.execute("INSERT INTO connector_challenges VALUES (?, ?, ?, ?, ?)",
                     (state_digest(nonce), owner, provider, redirect, int(time()) + 600))
    authorize, _, scopes, _ = CONNECTORS[provider]
    params = {"client_id": config[provider][0], "redirect_uri": redirect, "state": nonce, "response_type": "code"}
    if scopes:
        params["scope"] = scopes
    if authorize == GOOGLE_AUTHORIZE:
        params.update(access_type="offline", prompt="consent")
    if provider == "notion":
        params["owner"] = "user"
    return authorize + "?" + urlencode(params)


def consume_state(state):
    with database() as conn:
        result = conn.execute(
            """DELETE FROM connector_challenges WHERE state=?
            RETURNING owner, connector, redirect, expires""", (state_digest(state),)
        ).fetchone()
    if result is None or result[3] <= time():
        raise HTTPException(400, "Connection expired. Start again in the app.")
    return result[:3]


async def exchange_tokens(provider, payload):
    client_id, secret = connector_settings().get(provider, ("", ""))
    if not client_id or not secret:
        raise HTTPException(503, "This connector is unavailable.")
    token_url = CONNECTORS[provider][1]
    try:
        async with httpx.AsyncClient(timeout=10, follow_redirects=False) as client:
            if provider == "notion":
                response = await client.post(token_url, auth=(client_id, secret), json=payload)
            elif provider == "slack":
                response = await client.post(token_url, auth=(client_id, secret), data=payload)
            else:
                response = await client.post(token_url, data={**payload, "client_id": client_id, "client_secret": secret})
            response.raise_for_status()
            token = response.json()
            if not isinstance(token.get("access_token"), str) or not token["access_token"] or token.get("ok") is False:
                raise ValueError("Invalid token.")
            return {"access_token": token["access_token"], "refresh_token": token.get("refresh_token"),
                    "expires": int(time()) + int(token["expires_in"]) if token.get("expires_in") else None}
    except (httpx.HTTPError, ValueError, TypeError, KeyError, AttributeError):
        raise HTTPException(502, "The productivity provider did not authorize this connection.") from None


def set_token(owner, provider, token, previous=None):
    encrypted = cipher().encrypt(json.dumps(token).encode())
    with database() as conn:
        conn.lock(owner)
        if previous is None:
            conn.execute("""INSERT INTO connector_tokens VALUES (?, ?, ?)
                            ON CONFLICT(owner, connector) DO UPDATE SET token=excluded.token""",
                         (owner, provider, encrypted))
        else:
            count = conn.execute("UPDATE connector_tokens SET token=? WHERE owner=? AND connector=? AND token=?",
                                 (encrypted, owner, provider, previous)).rowcount
            if count != 1:
                raise HTTPException(409, "This connection changed. Reload its status.")


def disconnect(owner, provider):
    with database() as conn:
        conn.lock(owner)
        conn.execute("DELETE FROM connector_tokens WHERE owner=? AND connector=?", (owner, provider))
        conn.execute("DELETE FROM connector_challenges WHERE owner=? AND connector=?", (owner, provider))


def statuses(owner):
    configured = connector_settings()
    if not configured:
        return []
    with database() as conn:
        connected = {row[0] for row in conn.execute("SELECT connector FROM connector_tokens WHERE owner=?", (owner,))}
    return [{"provider": name, "connected": name in connected} for name in configured]


def stored_token(owner, provider):
    with database() as conn:
        return conn.execute("SELECT token FROM connector_tokens WHERE owner=? AND connector=?", (owner, provider)).fetchone()


async def access_token(owner, provider):
    row = await asyncio.to_thread(stored_token, owner, provider)
    if row is None:
        raise HTTPException(409, "Connect this service before executing.")
    try:
        token = json.loads(cipher().decrypt(row[0]))
    except (InvalidToken, ValueError):
        raise HTTPException(409, "Reconnect this service before executing.") from None
    if token.get("expires") and token["expires"] <= time() + 60:
        if not token.get("refresh_token"):
            raise HTTPException(409, "Reconnect this service before executing.")
        refreshed = await exchange_tokens(provider, {"grant_type": "refresh_token", "refresh_token": token["refresh_token"]})
        refreshed["refresh_token"] = refreshed.get("refresh_token") or token["refresh_token"]
        await asyncio.to_thread(set_token, owner, provider, refreshed, previous=row[0])
        token = refreshed
    return token["access_token"]


async def upcoming_meetings(owner):
    token = await access_token(owner, "calendar")
    start = datetime.now(timezone.utc)
    try:
        async with httpx.AsyncClient(timeout=12, follow_redirects=False) as client:
            response = await client.get(
                "https://www.googleapis.com/calendar/v3/calendars/primary/events",
                headers={"Authorization": f"Bearer {token}"},
                params={
                    "timeMin": start.isoformat(), "timeMax": (start + timedelta(days=7)).isoformat(),
                    "singleEvents": "true", "orderBy": "startTime", "maxResults": 80,
                    "fields": "items(summary,start,hangoutLink,conferenceData(entryPoints(entryPointType,uri)))",
                },
            )
            response.raise_for_status()
            meetings = []
            for item in response.json().get("items", [])[:80]:
                entry = next((point.get("uri") for point in item.get("conferenceData", {}).get("entryPoints", [])
                              if point.get("entryPointType") == "video"), None)
                link = item.get("hangoutLink") or entry
                begins = item.get("start", {}).get("dateTime")
                if not isinstance(link, str) or not isinstance(begins, str):
                    continue
                uri = urlsplit(link)
                if uri.scheme == "https" and uri.hostname and not uri.username and len(link) <= 2048:
                    meetings.append({"link": link, "starts": begins, "name": str(item.get("summary") or "Meeting")[:180]})
            return meetings
    except (httpx.HTTPError, ValueError, TypeError, KeyError, AttributeError):
        raise HTTPException(502, "Could not load upcoming Google Calendar meetings.") from None


def reserve(owner, identifier, digest):
    with database() as conn:
        conn.lock(owner)
        existing = known_receipt(conn, owner, identifier, digest)
        if existing:
            return existing
        conn.execute("INSERT INTO action_receipts VALUES (?, ?, ?, 'pending', NULL, ?)",
                     (owner, identifier, digest, int(time())))
    return None


def known_receipt(conn, owner, identifier, digest):
    existing = conn.execute(
        "SELECT digest, status, receipt FROM action_receipts WHERE owner=? AND id=?", (owner, identifier)
    ).fetchone()
    if existing is None:
        return None
    if existing[0] != digest:
        raise HTTPException(409, "This execution ID belongs to another action.")
    return {"status": existing[1], "receipt": existing[2]}


def finish(owner, identifier, status, receipt=None):
    with database() as conn:
        conn.execute("UPDATE action_receipts SET status=?, receipt=? WHERE owner=? AND id=?",
                     (status, receipt, owner, identifier))


def load_receipt(owner, identifier, digest):
    with database() as conn:
        return known_receipt(conn, owner, identifier, digest)


def date(raw):
    try:
        result = datetime.fromisoformat(raw.replace("Z", "+00:00"))
        if result.tzinfo is None:
            raise ValueError("Missing timezone.")
        return result.astimezone(timezone.utc)
    except (TypeError, ValueError, AttributeError):
        raise HTTPException(422, "Supply a date with a time zone.") from None


def provider_request(provider, action):
    if action.kind not in CONNECTORS[provider][3]:
        raise HTTPException(422, "The action is incompatible with this connector.")
    headers = {}
    if provider == "calendar":
        start, end = date(action.start), date(action.end)
        if end <= start:
            raise HTTPException(422, "The event end must follow its start.")
        url = "https://www.googleapis.com/calendar/v3/calendars/primary/events"
        data = {"id": action.id.hex, "summary": action.title, "description": action.body,
                "start": {"dateTime": start.isoformat()}, "end": {"dateTime": end.isoformat()}}
    elif provider == "tasks":
        url = "https://tasks.googleapis.com/tasks/v1/lists/@default/tasks"
        data = {"title": action.title, "notes": action.body}
        if action.start:
            data["due"] = date(action.start).isoformat()
    elif provider == "gmail":
        url = "https://gmail.googleapis.com/gmail/v1/users/me/drafts"
        message = EmailMessage()
        message["Subject"] = action.title.replace("\n", " ").replace("\r", " ")
        if action.destination:
            if not re.fullmatch(r"[^\s@,<>]+@[^\s@,<>]+\.[^\s@,<>]+", action.destination):
                raise HTTPException(422, "Enter one valid email address.")
            message["To"] = action.destination
        message.set_content(action.body)
        data = {"message": {"raw": base64.urlsafe_b64encode(message.as_bytes()).decode()}}
    elif provider == "notion":
        if not re.fullmatch(r"[0-9a-fA-F-]{32,36}", action.destination):
            raise HTTPException(422, "Choose a Notion parent page ID.")
        url = "https://api.notion.com/v1/pages"
        headers = {"Notion-Version": "2022-06-28"}
        data = {"parent": {"page_id": action.destination},
                "properties": {"title": {"type": "title", "title": [{"type": "text", "text": {"content": action.title}}]}},
                "children": [{"object": "block", "type": "paragraph",
                              "paragraph": {"rich_text": [{"type": "text", "text": {"content": action.body[i:i + 1800]}}]}}
                             for i in range(0, len(action.body), 1800)]}
    else:
        if not re.fullmatch(r"[CGD][A-Z0-9]{6,24}", action.destination):
            raise HTTPException(422, "Choose a Slack conversation ID.")
        url = "https://slack.com/api/chat.postMessage"
        data = {"channel": action.destination, "text": action.body or action.title, "unfurl_links": False,
                "unfurl_media": False, "mrkdwn": False}
    return url, headers, data


async def execute(owner, provider, action):
    url, headers, data = provider_request(provider, action)
    identifier = str(action.id)
    digest = hashlib.sha256((provider + action.model_dump_json()).encode()).hexdigest()
    prior = await asyncio.to_thread(load_receipt, owner, identifier, digest)
    if prior is not None:
        return prior
    # Authorize the service before reserving a new action.
    token = await access_token(owner, provider)
    prior = await asyncio.to_thread(reserve, owner, identifier, digest)
    if prior is not None:
        return prior
    try:
        async with httpx.AsyncClient(timeout=15, follow_redirects=False) as client:
            response = await client.post(url, headers={"Authorization": f"Bearer {token}", **headers}, json=data)
        if response.status_code in {400, 401, 403, 404, 422, 429}:
            await asyncio.to_thread(finish, owner, identifier, "failed")
            return {"status": "failed", "receipt": None}
        response.raise_for_status()
        result = response.json()
        if result.get("ok") is False:
            await asyncio.to_thread(finish, owner, identifier, "failed")
            return {"status": "failed", "receipt": None}
        receipt = result.get("id", result.get("ts"))
        if not isinstance(receipt, str) or not receipt:
            return {"status": "pending", "receipt": None}
        await asyncio.to_thread(finish, owner, identifier, "completed", receipt[:180])
        return {"status": "completed", "receipt": receipt[:180]}
    except (httpx.HTTPError, ValueError, AttributeError):
        # Never automatically repeat an action whose remote outcome is unknown.
        return {"status": "pending", "receipt": None}

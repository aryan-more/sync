"""Account-scoped history, shared templates and verified store entitlements."""

import asyncio
import hashlib
import json
import os
from datetime import datetime, timezone
from typing import Annotated, Literal
from uuid import UUID, uuid4

import httpx
from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field, StrictBool, StringConstraints

from .team_snippets import team_scopes
from .storage import PRODUCTIVITY_DB, configured, database


Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=80)]
TranscriptText = Annotated[str, StringConstraints(max_length=1_048_576)]


class CatalogRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    operation: Literal["list", "publish", "remove"]
    id: UUID | None = None
    scope: Name = "Community"
    kind: Literal["mode", "automation", "template", "vocabulary"] | None = None
    name: Name | None = None
    content: dict | None = None


class HistoryItem(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: UUID
    raw: TranscriptText
    text: Annotated[TranscriptText, StringConstraints(min_length=1)]
    created: int = Field(ge=0, le=4_102_444_800_000)
    updated: int = Field(ge=0, le=4_102_444_800_000)
    duration: int = Field(ge=0, le=86_400_000)
    meeting: StrictBool = False
    undo: list[tuple[TranscriptText, TranscriptText]] = Field(default_factory=list, max_length=20)


class HistoryRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    operation: Literal["read", "write"]
    revision: int = Field(default=0, ge=0)
    records: list[HistoryItem] = Field(default_factory=list, max_length=1000)


class SubscriptionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    refresh: StrictBool = False


CATALOG = """
CREATE TABLE IF NOT EXISTS catalog_entries (
    id TEXT PRIMARY KEY, owner TEXT NOT NULL, scope TEXT NOT NULL,
    name TEXT NOT NULL, kind TEXT NOT NULL, content TEXT NOT NULL,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
)
"""


def validate_entry(kind, content):
    def text(item, key, limit, *, required=False):
        value = item.get(key)
        return isinstance(value, str) and len(value) <= limit and "\x00" not in value and (not required or value.strip())

    if kind == "mode":
        return (all(text(content, key, length, required=key in {"id", "name", "icon"}) for key, length in {
            "id": 36, "name": 60, "icon": 16, "description": 180, "locale": 12, "model": 48,
            "instructions": 1200, "intensity": 16, "format": 20, "action": 20, "shortcut": 42,
        }.items()) and isinstance(content.get("onDevice"), bool)
                and isinstance(content.get("words"), list) and len(content["words"]) <= 40
                and all(isinstance(word, str) and 0 < len(word.strip()) <= 100 for word in content["words"]))
    if kind == "automation":
        steps = content.get("steps")
        return isinstance(steps, list) and 1 <= len(steps) <= 6 and all(
            isinstance(step, dict) and set(step) == {"kind", "title", "body"}
            and step["kind"] in ("task", "reminder", "event", "email", "message", "note", "agenda")
            and text(step, "title", 120, required=True) and text(step, "body", 4000)
            for step in steps
        )
    if kind == "template":
        return (
            text(content, "title", 80, required=True) and text(content, "body", 4000, required=True)
            and text(content, "category", 60) and text(content, "shortcut", 80)
        )
    words = content.get("words")
    return isinstance(words, list) and 1 <= len(words) <= 250 and all(
        isinstance(word, str) and 0 < len(word.strip()) <= 100 and "\x00" not in word for word in words
    )


def catalog(owner, subject, payload):
    namespace = json.loads(owner)[0]
    teams = team_scopes(os.getenv("SYPHA_TEAM_MEMBERS", "{}"), namespace, subject)
    scopes = {"Community": json.dumps([namespace, "community"])}
    scopes.update({name: json.dumps([namespace, "team", *scope]) for name, scope in teams.items()
                   if name != "Community"})
    if payload.scope not in scopes:
        raise HTTPException(403, "This team library is unavailable.")
    scope = scopes[payload.scope]
    with database(PRODUCTIVITY_DB) as conn:
        conn.schema(CATALOG)
        if payload.operation == "list":
            rows = conn.execute(
                "SELECT id, owner, name, kind, content FROM catalog_entries WHERE scope=? ORDER BY updated_at DESC, id LIMIT 200",
                (scope,),
            )
            return {"scopes": list(scopes), "entries": [
                {"id": identifier, "owned": author == owner, "name": name, "kind": kind, "content": json.loads(content)}
                for identifier, author, name, kind, content in rows
            ]}
        if payload.id is None:
            raise HTTPException(422, "Choose an entry identifier.")
        identifier = str(payload.id)
        conn.lock(owner, f"catalog:{identifier}")
        current = conn.execute("SELECT owner, scope FROM catalog_entries WHERE id=?", (identifier,)).fetchone()
        if current and current != (owner, scope):
            raise HTTPException(403, "Only the publisher can change this entry.")
        if payload.operation == "remove":
            conn.execute("DELETE FROM catalog_entries WHERE id=? AND owner=?", (identifier, owner))
            return {"ok": True}
        if not payload.name or not payload.content or not payload.kind:
            raise HTTPException(422, "Choose a template to publish.")
        if not validate_entry(payload.kind, payload.content):
            raise HTTPException(422, "Review the shared template fields.")
        if payload.scope == "Community" and payload.kind in {"template", "vocabulary"}:
            raise HTTPException(422, "Choose a team for vocabulary or text templates.")
        if conn.execute("SELECT COUNT(*) FROM catalog_entries WHERE owner=?", (owner,)).fetchone()[0] >= 50 and not current:
            raise HTTPException(429, "Remove an existing entry to publish another.")
        try:
            content = json.dumps(payload.content, ensure_ascii=False, allow_nan=False)
        except ValueError:
            raise HTTPException(422, "Invalid shared template.") from None
        if len(content.encode()) > 32_000:
            raise HTTPException(422, "This template is too large.")
        conn.execute(
            """INSERT INTO catalog_entries(id, owner, scope, name, kind, content) VALUES (?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET name=excluded.name, kind=excluded.kind,
                content=excluded.content, updated_at=CURRENT_TIMESTAMP""",
            (identifier, owner, scope, payload.name, payload.kind, content),
        )
        return {"ok": True}


HISTORY = """
CREATE TABLE IF NOT EXISTS transcript_snapshots (
    owner TEXT PRIMARY KEY, revision BIGINT NOT NULL,
    digest TEXT NOT NULL, ciphertext BYTEA NOT NULL
)
"""


def history(owner, payload):
    try:
        cipher = Fernet(os.getenv("SYPHA_HISTORY_ENCRYPTION_KEY", "").encode())
    except ValueError:
        raise HTTPException(503, "History sync encryption is not configured.") from None
    records = [record.model_dump(mode="json") for record in payload.records]
    if len({record["id"] for record in records}) != len(records):
        raise HTTPException(422, "Duplicate transcript identities.")
    serialized = json.dumps(sorted(records, key=lambda record: record["id"]), ensure_ascii=False).encode()
    if len(serialized) > 4_000_000:
        raise HTTPException(422, "This sync snapshot exceeds 4 MB.")
    digest = hashlib.sha256(serialized).hexdigest()
    with database(PRODUCTIVITY_DB) as conn:
        conn.schema(HISTORY)
        if payload.operation == "write":
            conn.lock(owner)
        row = conn.execute("SELECT revision, digest, ciphertext FROM transcript_snapshots WHERE owner=?", (owner,)).fetchone()
        revision = row[0] if row else 0
        if payload.operation == "read":
            try:
                records = json.loads(cipher.decrypt(row[2])) if row else []
            except (InvalidToken, ValueError):
                raise HTTPException(503, "This history snapshot could not be decrypted.") from None
        elif row and row[1] == digest:
            pass
        elif revision != payload.revision:
            raise HTTPException(409, "Another device updated history. Review the latest revision.")
        else:
            revision += 1
            conn.execute(
                """INSERT INTO transcript_snapshots(owner, revision, digest, ciphertext) VALUES(?,?,?,?)
                ON CONFLICT(owner) DO UPDATE SET revision=excluded.revision, digest=excluded.digest, ciphertext=excluded.ciphertext""",
                (owner, revision, digest, cipher.encrypt(serialized)),
            )
    return {"revision": revision, "records": records if payload.operation == "read" else []}


BILLING = """
CREATE TABLE IF NOT EXISTS billing_accounts (
    owner TEXT PRIMARY KEY, customer TEXT UNIQUE NOT NULL,
    premium INTEGER NOT NULL DEFAULT 0, verified_until BIGINT NOT NULL DEFAULT 0
)
"""
USAGE = """
CREATE TABLE IF NOT EXISTS cloud_usage (
    owner TEXT NOT NULL, period TEXT NOT NULL, used INTEGER NOT NULL,
    PRIMARY KEY(owner, period)
)
"""


def month():
    return datetime.now(timezone.utc).strftime("%Y-%m")


def read_billing(owner):
    with database(PRODUCTIVITY_DB) as conn:
        conn.schema(BILLING)
        conn.schema(USAGE)
        conn.lock(owner)
        conn.execute(
            "INSERT INTO billing_accounts(owner, customer) VALUES(?,?) ON CONFLICT(owner) DO NOTHING",
            (owner, uuid4().hex),
        )
        customer, premium, verified = conn.execute(
            "SELECT customer, premium, verified_until FROM billing_accounts WHERE owner=?", (owner,),
        ).fetchone()
        usage = conn.execute("SELECT used FROM cloud_usage WHERE owner=? AND period=?", (owner, month())).fetchone()
        return customer, bool(premium), verified, usage[0] if usage else 0


def quota(premium):
    try:
        return max(0, int(os.getenv("SYPHA_PREMIUM_MONTHLY_REQUESTS" if premium else "SYPHA_FREE_MONTHLY_REQUESTS",
                                   "3000" if premium else "100")))
    except ValueError:
        raise HTTPException(503, "Cloud usage limits are not configured correctly.") from None


async def subscription(owner, *, refresh=False):
    customer, premium, verified, used = await asyncio.to_thread(read_billing, owner)
    key = os.getenv("SYPHA_REVENUECAT_API_KEY")
    now = int(datetime.now(timezone.utc).timestamp())
    if not key:
        premium = False
    elif refresh or verified <= now:
        premium = False
        until = now + 120
        try:
            async with httpx.AsyncClient(timeout=8, follow_redirects=False) as client:
                result = await client.get(
                    f"https://api.revenuecat.com/v1/subscribers/{customer}",
                    headers={"Authorization": f"Bearer {key}"},
                )
                if result.status_code != 404:
                    result.raise_for_status()
                    entitlements = result.json()["subscriber"]["entitlements"]
                    access = entitlements.get(os.getenv("SYPHA_REVENUECAT_ENTITLEMENT", "sypha_pro"))
                    if isinstance(access, dict) and "expires_date" in access:
                        expiry = access["expires_date"]
                        if expiry is None:
                            premium = True
                        else:
                            dates = [expiry, access.get("grace_period_expires_date")]
                            expires = max(int(datetime.fromisoformat(value).timestamp()) for value in dates if value)
                            premium = expires > now
                            if premium:
                                until = min(until, expires)
        except (httpx.HTTPError, ValueError, KeyError, TypeError, AttributeError):
            raise HTTPException(503, "Store entitlements are temporarily unavailable.") from None

        def save_entitlement():
            with database(PRODUCTIVITY_DB) as conn:
                conn.execute(
                    "UPDATE billing_accounts SET premium=?, verified_until=? WHERE owner=? AND customer=?",
                    (int(premium), until, owner, customer),
                )

        await asyncio.to_thread(save_entitlement)
    return {"customer": customer, "billing": bool(key), "premium": premium, "period": month(), "used": used, "limit": quota(premium)}


async def consume(owner):
    if not configured(PRODUCTIVITY_DB):
        return
    account = await subscription(owner)
    if account["limit"] <= 0:
        raise HTTPException(429, "Monthly cloud request limit reached.", headers={"X-Sypha-Quota": "monthly"})

    def reserve():
        with database(PRODUCTIVITY_DB) as conn:
            conn.lock(owner)
            if not conn.execute("SELECT 1 FROM billing_accounts WHERE owner=? AND customer=?", (owner, account["customer"])).fetchone():
                raise HTTPException(409, "The workspace changed during the request.")
            charge = conn.execute(
                """INSERT INTO cloud_usage(owner, period, used) VALUES(?,?,1)
                ON CONFLICT(owner, period) DO UPDATE
                SET used=cloud_usage.used+1 WHERE cloud_usage.used < ?""",
                (owner, account["period"], account["limit"]),
            )
            if not charge.rowcount:
                raise HTTPException(429, "Monthly cloud request limit reached.", headers={"X-Sypha-Quota": "monthly"})

    await asyncio.to_thread(reserve)

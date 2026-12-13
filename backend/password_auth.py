"""Password sign-in for accounts provisioned by the gateway operator."""
import argparse
import hashlib
import json
import re
from dataclasses import dataclass
from functools import lru_cache
from getpass import getpass
from secrets import token_bytes, token_urlsafe
from threading import BoundedSemaphore
from time import time
from uuid import uuid4

from cryptography.exceptions import InvalidKey
from cryptography.hazmat.primitives.kdf.argon2 import Argon2id
from fastapi import HTTPException
from pydantic import BaseModel, ConfigDict, Field, SecretStr

from . import storage

NAMESPACE = "sypha:password"
TOKEN_PREFIX = "sypha_password_"
GUEST_NAMESPACE = "sypha:guest"
GUEST_TOKEN_PREFIX = "sypha_guest_"
SESSION_SECONDS = 12 * 60 * 60
ATTEMPT_WINDOW = 10 * 60
VERIFY_SLOTS = BoundedSemaphore(4)
SCHEMA = """
CREATE TABLE IF NOT EXISTS password_accounts (
    id TEXT PRIMARY KEY, email TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS password_sessions (
    token_hash TEXT PRIMARY KEY, account_id TEXT NOT NULL, expires BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS password_sessions_account ON password_sessions(account_id);
CREATE INDEX IF NOT EXISTS password_sessions_expires ON password_sessions(expires);
CREATE TABLE IF NOT EXISTS password_attempts (
    bucket TEXT PRIMARY KEY, attempts INTEGER NOT NULL, expires BIGINT NOT NULL
);
CREATE INDEX IF NOT EXISTS password_attempts_expires ON password_attempts(expires);
"""


@dataclass(frozen=True)
class Principal:
    namespace: str
    subject: str

    @property
    def owner(self):
        return json.dumps([self.namespace, self.subject])


class Credentials(BaseModel):
    model_config = ConfigDict(extra="forbid", hide_input_in_errors=True)
    email: str = Field(min_length=1, max_length=254)
    password: SecretStr = Field(min_length=1, max_length=256)


def email_key(value):
    value = value.strip().lower()
    if len(value) > 254 or not re.fullmatch(
        r"[a-z0-9.!#+_%&'*=/^{}|~-]{1,64}@[a-z0-9-]+(?:\.[a-z0-9-]+)+", value,
    ):
        raise ValueError("Enter a valid email address.")
    return value


def digest(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def guest_principal(token):
    if not re.fullmatch(GUEST_TOKEN_PREFIX + r"[A-Za-z0-9_-]{43}", token):
        raise HTTPException(401, "Invalid guest workspace credential.")
    return Principal(GUEST_NAMESPACE, digest(token))


def password_hash(password):
    return Argon2id(
        salt=token_bytes(16), length=32, iterations=2, lanes=1, memory_cost=19 * 1024,
    ).derive_phc_encoded(password.encode("utf-8"))


@lru_cache(maxsize=1)
def dummy_hash():
    return password_hash(token_urlsafe(32))


def provision(email, password, *, reset=False):
    email = email_key(email)
    if not 15 <= len(password) <= 256 or password.isspace():
        raise ValueError("Use a password between 15 and 256 characters.")
    encoded = password_hash(password)
    with storage.database(storage.AUTH_DB) as conn:
        conn.schema(SCHEMA)
        conn.lock(f"password-account:{email}")
        row = conn.execute("SELECT id FROM password_accounts WHERE email=?", (email,)).fetchone()
        if reset:
            if row is None:
                raise ValueError("This account does not exist.")
            conn.execute("UPDATE password_accounts SET password_hash=? WHERE id=?", (encoded, row[0]))
            conn.execute("DELETE FROM password_sessions WHERE account_id=?", (row[0],))
            conn.execute("DELETE FROM password_attempts WHERE bucket=?", ("email:" + digest(email),))
            return row[0]
        if row is not None:
            raise ValueError("This account already exists. Use --reset to change its password.")
        subject = str(uuid4())
        conn.execute("INSERT INTO password_accounts VALUES (?,?,?)", (subject, email, encoded))
        return subject


def reserve_attempt(email, source, now):
    account_bucket = "email:" + digest(email)
    limits = {account_bucket: 8, "source:" + digest(source): 40}
    with storage.database(storage.AUTH_DB) as conn:
        conn.schema(SCHEMA)
        conn.lock(*limits)
        conn.execute("DELETE FROM password_attempts WHERE expires <= ?", (now,))
        for bucket, limit in limits.items():
            update = conn.execute(
                """INSERT INTO password_attempts VALUES (?,1,?)
                ON CONFLICT(bucket) DO UPDATE SET attempts=password_attempts.attempts+1
                WHERE password_attempts.attempts < ?""",
                (bucket, now + ATTEMPT_WINDOW, limit),
            )
            if update.rowcount == 0:
                raise HTTPException(429, "Too many sign-in attempts. Try again later.",
                                    headers={"Retry-After": str(ATTEMPT_WINDOW)})
        account = conn.execute(
            "SELECT id, password_hash FROM password_accounts WHERE email=?", (email,),
        ).fetchone()
    return account_bucket, account


def sign_in(credentials, source):
    unauthorized = HTTPException(401, "Email or password is incorrect.")
    try:
        email = email_key(credentials.email)
    except ValueError:
        raise unauthorized from None
    if not VERIFY_SLOTS.acquire(blocking=False):
        raise HTTPException(429, "Sign-in is busy. Try again shortly.")
    try:
        bucket, account = reserve_attempt(email, source, int(time()))
        try:
            Argon2id.verify_phc_encoded(
                credentials.password.get_secret_value().encode("utf-8"),
                account[1] if account else dummy_hash(),
            )
        except InvalidKey:
            raise unauthorized from None
        if account is None:
            raise unauthorized
    finally:
        VERIFY_SLOTS.release()

    subject, encoded = account
    token = TOKEN_PREFIX + token_urlsafe(32)
    now = int(time())
    with storage.database(storage.AUTH_DB) as conn:
        conn.lock(f"password-account:{email}", bucket)
        current = conn.execute("SELECT password_hash FROM password_accounts WHERE id=?", (subject,)).fetchone()
        if current != (encoded,):
            raise unauthorized
        conn.execute("DELETE FROM password_attempts WHERE bucket=?", (bucket,))
        conn.execute("DELETE FROM password_sessions WHERE expires <= ?", (now,))
        conn.execute("INSERT INTO password_sessions VALUES (?,?,?)", (digest(token), subject, now + SESSION_SECONDS))
    return {"access_token": token, "subject": subject}


def authenticate(token):
    if not storage.configured(storage.AUTH_DB) or not re.fullmatch(TOKEN_PREFIX + r"[A-Za-z0-9_-]{43}", token):
        raise HTTPException(401, "Invalid or expired session.")
    with storage.database(storage.AUTH_DB) as conn:
        conn.schema(SCHEMA)
        row = conn.execute(
            """SELECT a.id FROM password_sessions AS s JOIN password_accounts AS a ON a.id=s.account_id
            WHERE s.token_hash=? AND s.expires>?""", (digest(token), int(time())),
        ).fetchone()
    if row is None:
        raise HTTPException(401, "Invalid or expired session.")
    return Principal(NAMESPACE, row[0])


def revoke(token):
    if storage.configured(storage.AUTH_DB) and re.fullmatch(TOKEN_PREFIX + r"[A-Za-z0-9_-]{43}", token):
        with storage.database(storage.AUTH_DB) as conn:
            conn.schema(SCHEMA)
            conn.execute("DELETE FROM password_sessions WHERE token_hash=?", (digest(token),))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Provision a Sypha Sync password account.")
    parser.add_argument("email")
    parser.add_argument("--reset", action="store_true", help="Change an existing password and revoke its sessions.")
    args = parser.parse_args()
    if not storage.configured(storage.AUTH_DB):
        parser.exit(1, f"Set {storage.AUTH_DB} or {storage.POSTGRES_DSN} first.\n")
    first = getpass("Password: ")
    if first != getpass("Repeat password: "):
        parser.exit(1, "Passwords do not match.\n")
    try:
        storage.initialize_postgres()
        print(f"Account subject: {provision(args.email, first, reset=args.reset)}")
    except (ValueError, storage.StorageUnavailable) as error:
        parser.exit(1, f"{error}\n")

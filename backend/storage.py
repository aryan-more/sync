"""Gateway storage shared by the PostgreSQL and local SQLite deployments."""

import os
import sqlite3
from contextlib import closing, contextmanager
from pathlib import Path

try:
    import psycopg
except ImportError:  # Local SQLite can still run before production dependencies are installed.
    psycopg = None


MODE_DB = "SYPHA_MODE_DATABASE"
TEAM_DB = "SYPHA_TEAM_SNIPPET_DATABASE"
WORKFLOW_DB = "SYPHA_WORKFLOW_DATABASE"
PRODUCTIVITY_DB = "SYPHA_PRODUCTIVITY_DATABASE"
AUTH_DB = "SYPHA_AUTH_DATABASE"
POSTGRES_DSN = "SYPHA_POSTGRES_DSN"

TABLES = {
    MODE_DB: ("mode_snapshots",),
    TEAM_DB: ("team_snippets",),
    WORKFLOW_DB: ("connector_tokens", "connector_challenges", "action_receipts"),
    PRODUCTIVITY_DB: ("catalog_entries", "transcript_snapshots", "billing_accounts", "cloud_usage"),
}

_DRIVER_ERRORS = (sqlite3.Error, psycopg.Error) if psycopg is not None else (sqlite3.Error,)


class StorageUnavailable(Exception):
    pass


def configured(setting):
    return bool(os.getenv(POSTGRES_DSN) or os.getenv(setting))


class Connection:
    def __init__(self, raw, postgres):
        self.raw = raw
        self.postgres = postgres

    def execute(self, statement, params=None):
        if self.postgres and params is not None:
            statement = statement.replace("?", "%s")
        return self.raw.execute(statement, params) if params is not None else self.raw.execute(statement)

    def schema(self, statements):
        if not self.postgres:
            self._create(statements)

    def _create(self, statements):
        for statement in statements.split(";"):
            if statement.strip():
                self.execute(statement)

    def lock(self, *keys):
        if self.postgres:
            for key in sorted(set(keys)):
                self.execute("SELECT pg_advisory_xact_lock(hashtextextended(?, 0))", (key,))
        elif not self.raw.in_transaction:
            self.execute("BEGIN IMMEDIATE")


@contextmanager
def database(setting=None):
    dsn = os.getenv(POSTGRES_DSN)
    path = os.getenv(setting) if setting else None
    if not dsn and not path:
        raise StorageUnavailable("Configure gateway storage.")
    if dsn and psycopg is None:
        raise StorageUnavailable("Install the PostgreSQL driver.")
    try:
        raw = psycopg.connect(dsn, connect_timeout=5) if dsn else sqlite3.connect(path, timeout=5)
        with closing(raw), raw:
            conn = Connection(raw, postgres=bool(dsn))
            if dsn:
                conn.execute("SET LOCAL lock_timeout = '5s'")
                conn.execute("SET LOCAL statement_timeout = '15s'")
                conn.execute("SET LOCAL TIME ZONE 'UTC'")
            else:
                conn.execute("PRAGMA secure_delete = ON")
            yield conn
    except _DRIVER_ERRORS as error:
        raise StorageUnavailable("Gateway storage is temporarily unavailable.") from error


def initialize_postgres():
    if not os.getenv(POSTGRES_DSN):
        return
    from . import mode_sync, password_auth, productivity, team_snippets, workflows

    with database() as conn:
        conn.lock("sypha:database-schema")
        for statements in (
            mode_sync.MIGRATION, team_snippets.MIGRATION, workflows.SCHEMA,
            productivity.CATALOG, productivity.HISTORY, productivity.BILLING, productivity.USAGE,
            password_auth.SCHEMA,
        ):
            conn._create(statements)
        for table in ("team_snippets", "connector_challenges", "catalog_entries"):
            conn.execute(f"CREATE INDEX IF NOT EXISTS {table}_owner ON {table}(owner)")


def delete_owner(owner):
    if os.getenv(POSTGRES_DSN):
        with database() as conn:
            conn.lock(owner)
            for names in TABLES.values():
                for table in names:
                    conn.execute(f"DELETE FROM {table} WHERE owner = ?", (owner,))
        return

    for setting, names in TABLES.items():
        path = os.getenv(setting)
        if not path or not Path(path).is_file():
            continue
        with database(setting) as conn:
            conn.lock(owner)
            for table in names:
                if conn.execute(
                    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", (table,),
                ).fetchone():
                    conn.execute(f"DELETE FROM {table} WHERE owner = ?", (owner,))

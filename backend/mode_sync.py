"""Owner-scoped voice-mode snapshots."""
import json
from uuid import uuid4
from .storage import MODE_DB, database

MIGRATION = """
CREATE TABLE IF NOT EXISTS mode_snapshots (
    id TEXT PRIMARY KEY,
    owner TEXT NOT NULL UNIQUE,
    revision BIGINT NOT NULL CHECK (revision > 0),
    library TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
)
"""


class ModeConflict(Exception):
    pass


def sync(owner, operation, revision, library):
    if operation == "write":
        value = json.loads(library)
        if not isinstance(value, dict) or value.get("version") != 1:
            raise ValueError("Invalid mode library.")
        if not isinstance(value.get("custom"), list) or len(value["custom"]) > 30:
            raise ValueError("Invalid custom modes.")
        if not isinstance(value.get("active"), str):
            raise ValueError("Invalid active mode.")
    with database(MODE_DB) as conn:
        conn.schema(MIGRATION)
        if operation == "write":
            conn.lock(owner)
        row = conn.execute(
            "SELECT revision, library FROM mode_snapshots WHERE owner=?", (owner,)
        ).fetchone()
        current = row[0] if row else 0
        if operation == "read":
            return {
                "revision": current,
                "library": row[1] if row else '{"version":1,"active":"dictation","custom":[]}',
            }
        # Safe retry after a successful write whose response was lost.
        if row and row[1] == library:
            return {"revision": current, "library": library}
        if current != revision:
            raise ModeConflict()
        conn.execute(
            """INSERT INTO mode_snapshots(id, owner, revision, library) VALUES (?, ?, ?, ?)
            ON CONFLICT(owner) DO UPDATE SET revision=excluded.revision,
              library=excluded.library, updated_at=CURRENT_TIMESTAMP""",
            (str(uuid4()), owner, current + 1, library),
        )
        return {"revision": current + 1, "library": library}

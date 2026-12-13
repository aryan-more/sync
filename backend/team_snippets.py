"""Team templates scoped to workspace memberships."""
import json

from fastapi import HTTPException
from .password_auth import GUEST_NAMESPACE
from .storage import TEAM_DB, database

MIGRATION = """
CREATE TABLE IF NOT EXISTS team_snippets (
    team TEXT NOT NULL,
    id TEXT NOT NULL,
    owner TEXT NOT NULL,
    snippet TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY(team, id)
)
"""


def teams_for(config, subject):
    try:
        memberships = json.loads(config)
        if not isinstance(memberships, dict) or any(
            not team.strip() or len(team) > 80 or not isinstance(members, list)
            or any(not isinstance(item, str) or not item for item in members)
            for team, members in memberships.items()
        ):
            raise ValueError("Invalid team membership map.")
        return sorted(team for team, members in memberships.items() if subject in members)
    except (TypeError, AttributeError, ValueError):
        raise HTTPException(503, "Team membership is not configured.") from None


def team_scopes(config, namespace, subject):
    scopes = {team: (team,) for team in teams_for(config, subject)}
    if namespace == GUEST_NAMESPACE:
        scopes["My guest workspace"] = ("My guest workspace", subject)
    return scopes


def handle_team_snippets(config, namespace, subject, payload):
    teams = team_scopes(config, namespace, subject)
    if not teams:
        if payload.operation == "list":
            return {"teams": [], "snippets": []}
        deny()
    if payload.operation != "list" and payload.team not in teams:
        deny()
    owner = json.dumps([namespace, subject])
    with database(TEAM_DB) as conn:
        conn.schema(MIGRATION)
        if payload.operation == "list":
            items = []
            for team in teams:
                for identifier, author, snippet in conn.execute(
                    "SELECT id, owner, snippet FROM team_snippets WHERE team=? ORDER BY updated_at DESC LIMIT 200",
                    (json.dumps([namespace, *teams[team]]),),
                ):
                    items.append({"id": identifier, "team": team, "owned": author == owner, "snippet": json.loads(snippet)})
            return {"teams": list(teams), "snippets": items}
        team_key = json.dumps([namespace, *teams[payload.team]])
        conn.lock(owner, f"team-snippets:{team_key}")
        current = conn.execute(
            "SELECT owner FROM team_snippets WHERE team=? AND id=?", (team_key, str(payload.id))
        ).fetchone()
        if current and current[0] != owner:
            deny()
        if payload.operation == "delete":
            conn.execute("DELETE FROM team_snippets WHERE team=? AND id=? AND owner=?",
                         (team_key, str(payload.id), owner))
        else:
            if not current and conn.execute(
                "SELECT COUNT(*) FROM team_snippets WHERE team=?", (team_key,)
            ).fetchone()[0] >= 200:
                raise HTTPException(409, "This team's library is full.")
            conn.execute(
                """INSERT INTO team_snippets(team, id, owner, snippet) VALUES (?, ?, ?, ?)
                ON CONFLICT(team, id) DO UPDATE SET snippet=excluded.snippet, updated_at=CURRENT_TIMESTAMP""",
                (team_key, str(payload.id), owner, payload.snippet.model_dump_json()),
            )
        return {"ok": True}


def deny():
    raise HTTPException(403, "Access to this team snippet is unavailable.")

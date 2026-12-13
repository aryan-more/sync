"""Copy existing gateway SQLite rows into an empty PostgreSQL deployment."""
import os
import sqlite3
from contextlib import closing
from pathlib import Path

from . import storage


def migrate():
    if not os.getenv(storage.POSTGRES_DSN):
        raise ValueError("Set SYPHA_POSTGRES_DSN to the empty target database.")
    tables = {**storage.TABLES, storage.AUTH_DB: ("password_accounts",)}
    sources = {
        setting: Path(path).resolve()
        for setting in tables
        if (path := os.getenv(setting))
    }
    if not sources or any(not source.is_file() for source in sources.values()):
        raise ValueError("Set the legacy SQLite file variables to existing source files.")
    storage.initialize_postgres()
    target_tables = [table for names in tables.values() for table in names]
    counts = {}
    with storage.database() as target:
        target.execute(f"LOCK TABLE {', '.join(target_tables)} IN SHARE ROW EXCLUSIVE MODE")
        if any(target.execute(f"SELECT 1 FROM {table} LIMIT 1").fetchone() for table in target_tables):
            raise ValueError("The PostgreSQL target already contains gateway data.")
        for setting, path in sources.items():
            with closing(sqlite3.connect(f"{path.as_uri()}?mode=ro", uri=True)) as source:
                source.execute("BEGIN")
                for table in tables[setting]:
                    exists = source.execute(
                        "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", (table,),
                    ).fetchone()
                    if not exists:
                        continue
                    columns = target.execute(f"SELECT * FROM {table} WHERE FALSE").description
                    names = ", ".join('"' + column.name.replace('"', '""') + '"' for column in columns)
                    placeholders = ", ".join(["%s"] * len(columns))
                    sql = f"INSERT INTO {table} ({names}) VALUES ({placeholders})"
                    rows = source.execute(f"SELECT {names} FROM {table}")
                    count = 0
                    with target.raw.cursor() as cursor:
                        while batch := rows.fetchmany(500):
                            cursor.executemany(sql, batch)
                            count += len(batch)
                    counts[table] = count
    return counts


if __name__ == "__main__":
    try:
        for name, count in migrate().items():
            print(f"{name}: {count}")
    except (ValueError, sqlite3.Error, storage.StorageUnavailable) as error:
        raise SystemExit(str(error)) from None

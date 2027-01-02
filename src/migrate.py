"""Brings the database up to date. Usage: python -m src.migrate before | after

before: runs ahead of a release. It only adds things, so the version that is still running keeps working.
after:  runs when every copy is on the new version. It removes what nobody uses any more.

Files with "_contract_" in their name belong to "after". Within a file, an empty line separates the steps.
Every step is saved by itself, so no lock is held longer than one step. If a step fails, the whole file runs
again next time, so each step must be safe to repeat.
"""

import json
import logging
import re
import sys
import time
from pathlib import Path

import psycopg2
from psycopg2.errors import LockNotAvailable

from src import database

MIGRATIONS = Path(__file__).parent.parent / "migrations"
ONE_AT_A_TIME = (
    2027  # any number, as long as every copy of this program uses the same one
)
ATTEMPTS = 10
PAUSE_SECONDS = 2
log = logging.getLogger("migrate")


def steps(sql: str) -> list[str]:
    blocks = (
        re.sub(r"^--.*$", "", block, flags=re.MULTILINE).strip()
        for block in re.split(r"\n\s*\n", sql)
    )
    return [block for block in blocks if block]


def patiently(action, error: type[Exception]):
    """Try a few times. The database may still be starting, or a busy table may not be free yet."""
    for attempt in range(1, ATTEMPTS + 1):
        try:
            return action()
        except error as exc:
            log.warning(json.dumps({"event": "migrate_retry", "error": str(exc)[:200]}))
            if attempt == ATTEMPTS:
                raise
            time.sleep(PAUSE_SECONDS)


def run(when: str, dsn: str) -> list[str]:
    """Apply what is missing and return the names of the files that ran."""
    conn = patiently(
        lambda: psycopg2.connect(dsn, connect_timeout=5), psycopg2.OperationalError
    )
    conn.autocommit = True
    applied = []
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT pg_advisory_lock(%s)", (ONE_AT_A_TIME,))
            # Waiting for a lock also blocks everyone who queues up behind us, so give up quickly and retry.
            cur.execute("SET lock_timeout = '2s'")
            cur.execute(
                "CREATE TABLE IF NOT EXISTS schema_migrations ("
                "name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())"
            )
            cur.execute("SELECT name FROM schema_migrations")
            done = {name for (name,) in cur.fetchall()}
            for file in sorted(MIGRATIONS.glob("*.sql")):
                if file.name in done or ("_contract_" in file.name) != (
                    when == "after"
                ):
                    continue
                for step in steps(file.read_text(encoding="utf-8")):
                    patiently(lambda step=step: cur.execute(step), LockNotAvailable)
                cur.execute(
                    "INSERT INTO schema_migrations (name) VALUES (%s)", (file.name,)
                )
                applied.append(file.name)
                log.info(json.dumps({"event": "migrated", "file": file.name}))
    finally:
        conn.close()  # also gives back the advisory lock
    return applied


def main(arguments: list[str]) -> None:
    if arguments not in (["before"], ["after"]):
        sys.exit(__doc__)
    # "Nothing to do" and "I can't find anything" look the same from here on. An image without its scripts has to stop
    # the release before the version that is running is touched.
    if not any(MIGRATIONS.glob("*.sql")):
        sys.exit(f"There are no scripts in {MIGRATIONS}. This image is incomplete.")
    run(arguments[0], database.dsn())
    log.info(json.dumps({"event": "database_up_to_date", "when": arguments[0]}))


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    main(sys.argv[1:])

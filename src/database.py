"""Where the database is, and the user and password that are valid right now."""

import os
from pathlib import Path

import psycopg2
from psycopg2.extensions import parse_dsn
from psycopg2.pool import ThreadedConnectionPool

# Without a limit, a connection to a database that is gone hangs for minutes, and the log only says that
# every connection is busy (game day, scenario 1).
CONNECT_TIMEOUT = 3


def dsn() -> str:
    """Vault writes the address with the current password to a file, and replaces it when the password changes."""
    if file := os.getenv("DATABASE_URL_FILE"):
        return Path(file).read_text(encoding="utf-8").strip()
    return os.environ.get(
        "DATABASE_URL", "postgresql://taskflow:taskflow@localhost:5440/taskflow"
    )


def connect():
    return psycopg2.connect(dsn(), connect_timeout=CONNECT_TIMEOUT)


class Pool(ThreadedConnectionPool):
    """A pool that follows a change of user without a restart."""

    def __init__(self, largest: int):
        super().__init__(1, largest, dsn(), connect_timeout=CONNECT_TIMEOUT)

    def _connect(self, key=None):
        self._args = (dsn(),)
        conn = super()._connect(key)
        # Each request sends one statement, and PostgreSQL already treats one statement as all or nothing. Without
        # this line, psycopg2 adds BEGIN and COMMIT, each a trip of its own. With a database 200 ms away, requests
        # held a connection for 600 ms instead of 200, the 15 connections ran out, and most requests failed
        # (chaos test, TC 12.3).
        conn.autocommit = True
        return conn

    def putconn(self, conn, key=None, close=False):
        old_user = not conn.closed and conn.info.user != parse_dsn(dsn()).get("user")
        super().putconn(conn, key, close or old_user)

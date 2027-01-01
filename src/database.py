"""Where the database is, and the user and password that are valid right now."""

import os
import select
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
    """Connections that stay open, and that follow a change of user without a restart.

    The chaos test (TC 12.3) put the database 200 ms away, and most requests failed. Two things were wrong:
    - psycopg2 keeps only its *smallest* number of connections open and closes the others after every use. Ours was
      1, so nearly every request opened a new one, which takes many trips to the database and back.
    - It sends BEGIN and COMMIT around every question, each a trip of its own. Our requests send one statement, and
      PostgreSQL already treats one statement as all or nothing.
    """

    def __init__(self, size: int):
        super().__init__(size, size, dsn(), connect_timeout=CONNECT_TIMEOUT)

    def _connect(self, key=None):
        self._args = (dsn(),)
        conn = super()._connect(key)
        conn.autocommit = True
        return conn

    def getconn(self, key=None):
        conn = super().getconn(key)
        for _ in range(self.maxconn):
            # The database never speaks first. If there is something to read, it has hung up, for example because it
            # was restarted. This looks at our own machine only, so it costs no trip.
            if not select.select([conn], [], [], 0)[0]:
                break
            super().putconn(conn, key, close=True)
            conn = super().getconn(key)
        return conn

    def putconn(self, conn, key=None, close=False):
        old_user = not conn.closed and conn.info.user != parse_dsn(dsn()).get("user")
        super().putconn(conn, key, close or old_user)

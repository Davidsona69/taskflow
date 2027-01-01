"""The real API and worker code against a real PostgreSQL and Redis, started by Testcontainers."""

import importlib
import json
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import urlsplit

import psycopg2
import pytest
from fastapi.testclient import TestClient
from psycopg2.extensions import TRANSACTION_STATUS_IDLE
from testcontainers.postgres import PostgresContainer
from testcontainers.redis import RedisContainer

from src import main, migrate, worker


@pytest.fixture(scope="session")
def stack():
    with (
        PostgresContainer("postgres:16-alpine", driver=None) as pg,
        RedisContainer("redis:7-alpine") as rd,
    ):
        yield (
            pg.get_connection_url(),
            f"redis://{rd.get_container_host_ip()}:{rd.get_exposed_port(6379)}/0",
        )


@pytest.fixture
def client(stack, monkeypatch):
    monkeypatch.setenv("DATABASE_URL", stack[0])
    monkeypatch.setenv("REDIS_URL", stack[1])
    importlib.reload(main)
    importlib.reload(worker)
    worker.queue.flushdb()
    migrate.run("before", stack[0])
    with TestClient(main.app) as client:
        yield client


def drain():
    """Run the worker's own code until the queue is empty."""
    while raw := worker.queue.lpop(worker.QUEUE):
        worker.handle(raw)


def dead_letters():
    return worker.queue.lrange(worker.DEAD_LETTERS, 0, -1)


def test_create_and_list_round_trip(client):
    created = client.post("/tasks", json={"title": "integration"}).json()
    assert any(t["id"] == created["id"] for t in client.get("/tasks").json())


def test_more_requests_than_connections_wait_their_turn(client):
    with ThreadPoolExecutor(max_workers=main.POOL_SIZE * 3) as requests:
        codes = list(
            requests.map(lambda _: client.get("/tasks").status_code, range(200))
        )
    assert set(codes) == {200}


def test_a_completed_task_goes_through_the_queue(client):
    created = client.post("/tasks", json={"title": "queue me"}).json()
    assert client.post(f"/tasks/{created['id']}/complete").status_code == 202
    drain()
    task = next(t for t in client.get("/tasks").json() if t["id"] == created["id"])
    assert task["done"] is True
    assert dead_letters() == []


def test_a_message_from_the_previous_version_still_works(client):
    """During a release, old API copies and new workers run side by side. Old messages have no queued_at."""
    created = client.post("/tasks", json={"title": "old message"}).json()
    worker.queue.rpush(worker.QUEUE, json.dumps({"id": created["id"]}))
    drain()
    assert dead_letters() == []


def test_the_api_follows_a_change_of_user_without_a_restart(
    client, stack, monkeypatch, tmp_path
):
    """What a planned password rotation does: a second user appears, and the file Vault writes changes."""
    with main.cursor() as cur:
        cur.execute("CREATE ROLE next_user LOGIN PASSWORD 'next' IN ROLE CURRENT_USER")
    address = urlsplit(stack[0])
    file = tmp_path / "database-url"
    file.write_text(
        address._replace(
            netloc=f"next_user:next@{address.hostname}:{address.port}"
        ).geturl()
    )
    monkeypatch.setenv("DATABASE_URL_FILE", str(file))

    def who():
        with main.cursor() as cur:
            cur.execute("SELECT session_user")
            return cur.fetchone()[0]

    assert who() == "next_user"


def test_a_request_makes_one_trip_to_the_database(client):
    with main.cursor() as cur:
        cur.execute("SELECT 1")
        status = cur.connection.info.transaction_status
    assert status == TRANSACTION_STATUS_IDLE  # no BEGIN was sent, so no COMMIT is due


def connection_ids(how_many: int) -> set[int]:
    """Use several connections at the same moment, and return which ones they were."""
    used = [main.pool.getconn() for _ in range(how_many)]
    ids = {conn.info.backend_pid for conn in used}
    for conn in used:
        main.pool.putconn(conn)
    return ids


def test_connections_stay_open_between_requests(client):
    assert connection_ids(3) == connection_ids(3)


def test_users_do_not_notice_that_the_database_closed_our_connections(client, stack):
    with psycopg2.connect(stack[0]) as conn, conn.cursor() as cur:
        cur.execute(
            "SELECT pg_terminate_backend(pid) FROM pg_stat_activity"
            " WHERE pid <> pg_backend_pid() AND backend_type = 'client backend'"
        )
    time.sleep(0.5)
    assert client.get("/tasks").status_code == 200


def test_busy_connections_are_counted(client):
    with main.cursor():
        assert "db_connections_busy 1.0" in client.get("/metrics").text
    assert "db_connections_busy 0.0" in client.get("/metrics").text


def test_a_migration_never_runs_twice(client, stack):
    assert migrate.run("before", stack[0]) == []


def test_the_api_works_before_and_after_the_old_column_is_gone(client, stack):
    def columns():
        with main.cursor() as cur:
            cur.execute(
                "SELECT column_name FROM information_schema.columns WHERE table_name = 'tasks'"
            )
            return {name for (name,) in cur.fetchall()}

    assert client.post("/tasks", json={"title": "before"}).status_code == 201
    assert columns() == {"id", "title", "name", "done"}
    migrate.run("after", stack[0])
    assert client.post("/tasks", json={"title": "after"}).status_code == 201
    assert columns() == {"id", "name", "done"}
    assert [t["title"] for t in client.get("/tasks?limit=2").json()] == [
        "after",
        "before",
    ]


def test_a_message_that_is_not_json_is_dead_lettered_at_once(client):
    worker.queue.rpush(worker.QUEUE, b"not json")
    drain()
    assert dead_letters() == [b"not json"]


def test_a_message_that_keeps_failing_is_retried_three_times(client, monkeypatch):
    attempts = []
    real_process = worker.process
    monkeypatch.setattr(
        worker, "process", lambda payload: (attempts.append(1), real_process(payload))
    )
    worker.queue.rpush(worker.QUEUE, json.dumps({"id": 999_999}))
    drain()
    assert len(attempts) == 4  # the first try and three retries
    assert [json.loads(raw)["id"] for raw in dead_letters()] == [999_999]


def test_an_idle_worker_keeps_running(client, caplog):
    """A quiet queue once killed the worker: the Redis client timed out before the wait ended."""
    caplog.set_level("WARNING", logger="worker")
    thread = threading.Thread(target=worker.run, daemon=True)
    thread.start()
    time.sleep(worker.WAIT_SECONDS + 2)
    assert thread.is_alive()
    worker.stopping = True
    thread.join(timeout=worker.WAIT_SECONDS + 2)
    assert not thread.is_alive()
    assert caplog.records == []


def test_a_database_outage_does_not_use_up_retries(client, monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "postgresql://nobody@localhost:1/none")
    monkeypatch.setattr(worker, "OUTAGE_PAUSE_SECONDS", 0)
    worker.handle(b'{"id": 1}')
    assert worker.queue.lrange(worker.QUEUE, 0, -1) == [b'{"id": 1}']
    assert dead_letters() == []

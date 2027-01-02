"""Marks tasks as done, one queued message at a time.

A message that fails because of its own content is retried MAX_RETRIES times and then moved to the
dead-letter list, where a person can look at it. Nothing is ever dropped silently.
"""

import json
import logging
import os
import signal
import time

import psycopg2
import redis
from prometheus_client import start_http_server

from src import telemetry

telemetry.set_up("taskflow-worker")
log = logging.getLogger("worker")

DSN = os.environ.get(
    "DATABASE_URL", "postgresql://taskflow:taskflow@localhost:5440/taskflow"
)
QUEUE = "tasks:complete"
DEAD_LETTERS = "tasks:dead"
MAX_RETRIES = 3
OUTAGE_PAUSE_SECONDS = 2
WAIT_SECONDS = 5

# The client gives up on a silent connection after 5 seconds by default, which is exactly how long an
# idle worker waits for a message. Its limit has to be longer than the wait, or a quiet queue looks
# like a failure.
queue = redis.Redis.from_url(
    os.environ.get("REDIS_URL", "redis://localhost:6379/0"),
    socket_timeout=WAIT_SECONDS + 5,
)
stopping = False


def process(payload: dict) -> None:
    conn = psycopg2.connect(DSN, connect_timeout=3)
    try:
        with conn, conn.cursor() as cur:
            cur.execute("UPDATE tasks SET done = true WHERE id = %s", (payload["id"],))
            if cur.rowcount == 0:
                raise LookupError(f"no task with id {payload['id']}")
    finally:
        conn.close()
    telemetry.COMPLETED.labels("done").inc()
    if "queued_at" in payload:
        telemetry.COMPLETION_TIME.observe(time.time() - payload["queued_at"])
    log.info(json.dumps({"event": "task_completed", "id": payload["id"]}))


def retry_or_bury(raw: bytes, error: Exception) -> None:
    """Send a failed message to the back of the queue, or to the dead-letter list."""
    try:
        payload = json.loads(raw)
        retries = payload.get("retries", 0)
    except (
        ValueError,
        AttributeError,
    ):  # not JSON, or not an object: retrying cannot help
        retries = MAX_RETRIES
    dead = retries >= MAX_RETRIES
    telemetry.COMPLETED.labels("dead" if dead else "retried").inc()
    if dead:
        queue.rpush(DEAD_LETTERS, raw)
    else:
        queue.rpush(QUEUE, json.dumps({**payload, "retries": retries + 1}))
    log.error(
        json.dumps(
            {
                "event": "task_dead_lettered" if dead else "task_retried",
                "retries": retries,
                "error": str(error)[:200],
            }
        )
    )


def handle(raw: bytes) -> None:
    try:
        process(json.loads(raw))
    except psycopg2.OperationalError as exc:
        # The database is down. That is not the message's fault, so it goes back to the front without
        # using up a retry. Otherwise one short outage would bury the whole queue.
        queue.lpush(QUEUE, raw)
        log.warning(json.dumps({"event": "db_unavailable", "error": str(exc)[:200]}))
        time.sleep(OUTAGE_PAUSE_SECONDS)
    except (psycopg2.Error, LookupError, TypeError, ValueError) as exc:
        retry_or_bury(raw, exc)


def stop(signum, _frame) -> None:
    """On SIGTERM, finish the current message and leave, instead of dying halfway through it."""
    global stopping
    stopping = True
    log.info(json.dumps({"event": "worker_stopping", "signal": signum}))


def run() -> None:
    log.info(json.dumps({"event": "worker_started"}))
    while not stopping:
        try:
            item = queue.blpop(QUEUE, timeout=WAIT_SECONDS)  # bounded, not a busy loop
            if item:
                handle(item[1])
        except (redis.ConnectionError, redis.TimeoutError) as exc:
            log.warning(
                json.dumps({"event": "redis_unavailable", "error": str(exc)[:200]})
            )
            time.sleep(OUTAGE_PAUSE_SECONDS)
    log.info(json.dumps({"event": "worker_stopped"}))


if __name__ == "__main__":
    # Asked from Redis whenever Prometheus comes by, so the numbers are never old.
    telemetry.QUEUE_DEPTH.set_function(lambda: queue.llen(QUEUE))
    telemetry.DEAD_LETTERS.set_function(lambda: queue.llen(DEAD_LETTERS))
    start_http_server(int(os.getenv("METRICS_PORT", "9100")))
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    run()

import json
import logging
import os
import time
from contextlib import contextmanager
from threading import BoundedSemaphore

import psycopg2
import redis
from fastapi import FastAPI, HTTPException, Query, Request, Response
from fastapi.responses import JSONResponse
from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor
from opentelemetry.instrumentation.psycopg2 import Psycopg2Instrumentor
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from psycopg2.pool import PoolError
from pydantic import BaseModel

from src import database, migrate, telemetry

telemetry.set_up("taskflow-api")
# One span for each SQL statement. The check looks for "psycopg2", and ours is called "psycopg2-binary".
Psycopg2Instrumentor().instrument(skip_dep_check=True)
log = logging.getLogger("taskflow")

VERSION = os.getenv("APP_VERSION", "dev")

app = FastAPI(title="TaskFlow", version=VERSION)
app.middleware("http")(telemetry.measure_requests)
FastAPIInstrumentor.instrument_app(app, excluded_urls="healthz,readyz,metrics")
POOL_SIZE = int(os.getenv("DB_POOL_SIZE", "10"))
POOL_WAIT_SECONDS = 5
pool: database.Pool | None = None
# The pool raises an error when every connection is busy. The semaphore makes requests wait their turn.
free_connections = BoundedSemaphore(POOL_SIZE)
telemetry.CONNECTIONS_ALLOWED.set(POOL_SIZE)
queue = redis.Redis.from_url(os.getenv("REDIS_URL", "redis://localhost:6379/0"))


class Task(BaseModel):
    title: str
    done: bool = False


@contextmanager
def cursor():
    if not free_connections.acquire(timeout=POOL_WAIT_SECONDS):
        raise PoolError("every database connection is busy")
    try:
        with telemetry.CONNECTIONS_BUSY.track_inprogress():
            conn = pool.getconn()
            try:
                with conn.cursor() as cur:
                    yield cur
            finally:
                pool.putconn(conn)  # returning the connection matters
    finally:
        free_connections.release()


@app.exception_handler(PoolError)
@app.exception_handler(psycopg2.OperationalError)
def database_unavailable(_request: Request, exc: psycopg2.Error) -> JSONResponse:
    """503 says try again later. A 500 would say the application itself is broken."""
    log.error(json.dumps({"event": "db_unavailable", "error": str(exc)[:200]}))
    return JSONResponse({"detail": "database unavailable"}, status_code=503)


@app.on_event("startup")
def startup() -> None:
    global pool
    for attempt in range(10):
        try:
            pool = database.Pool(POOL_SIZE)
            with cursor() as cur:
                cur.execute("SELECT to_regclass('tasks') IS NULL")
                empty = cur.fetchone()[0]
            if empty:
                # A job makes the tables before every release. But Argo CD leaves such jobs out when it only
                # repairs something. After production had been deleted, every copy was "ready" again within a
                # minute, and every request failed, because there were no tables (TC 15.5).
                migrate.run("before", database.dsn())
            log.info(json.dumps({"event": "db_connected", "attempt": attempt}))
            return
        except psycopg2.Error as exc:
            log.warning(
                json.dumps(
                    {"event": "db_retry", "attempt": attempt, "error": str(exc)[:200]}
                )
            )
            time.sleep(min(2**attempt, 10))
    raise RuntimeError("database unreachable after 10 attempts")


@app.get("/healthz")
def healthz():
    """Liveness: is THIS process wedged? Must not touch dependencies."""
    return {"status": "ok", "version": VERSION}


@app.get("/readyz")
def readyz():
    """Readiness: can this instance serve traffic right now?"""
    try:
        with cursor() as cur:
            cur.execute(
                "SELECT 1 FROM tasks LIMIT 1"
            )  # a database without our table is no use
        return {"status": "ready"}
    except psycopg2.Error as exc:
        raise HTTPException(status_code=503, detail="database unavailable") from exc


@app.get("/metrics", include_in_schema=False)
def metrics():
    """The numbers Prometheus collects every 15 seconds."""
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/tasks")
def list_tasks(
    done: bool | None = None,
    limit: int = Query(default=100, ge=1, le=1000),
    before: int | None = None,
):
    """The newest tasks first. For the next page, pass the last id you received as `before`."""
    with cursor() as cur:
        cur.execute(
            "SELECT id, name, done FROM tasks"
            " WHERE (%(done)s::boolean IS NULL OR done = %(done)s)"
            " AND (%(before)s::integer IS NULL OR id < %(before)s)"
            " ORDER BY id DESC LIMIT %(limit)s",
            {"done": done, "before": before, "limit": limit},
        )
        return [{"id": r[0], "title": r[1], "done": r[2]} for r in cur.fetchall()]


@app.post("/tasks", status_code=201)
def create_task(task: Task):
    with cursor() as cur:
        cur.execute(
            "INSERT INTO tasks (name, done) VALUES (%s, %s) RETURNING id",
            (task.title, task.done),
        )
        task_id = cur.fetchone()[0]
    return {"id": task_id, **task.model_dump()}


@app.post("/tasks/{task_id}/complete", status_code=202)
def complete_task(task_id: int):
    """Queue the work and answer at once. 202 means accepted, not finished."""
    try:
        queue.rpush(
            "tasks:complete", json.dumps({"id": task_id, "queued_at": time.time()})
        )
    except (redis.ConnectionError, redis.TimeoutError) as exc:
        raise HTTPException(status_code=503, detail="queue unavailable") from exc
    return {"status": "queued", "id": task_id}

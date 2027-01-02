"""Replace hello() with your own code. Keep the three addresses that the cluster uses."""

import time

from fastapi import FastAPI, Request, Response
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Histogram,
    generate_latest,
)

app = FastAPI(title="myservice")
REQUESTS = Counter("http_requests_total", "HTTP requests", ["route", "status"])
SECONDS = Histogram(
    "http_request_duration_seconds", "Time to answer a request", ["route"]
)


@app.middleware("http")
async def measure(request: Request, call_next):
    start, status = time.perf_counter(), 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        # The pattern, such as /things/{id}, never the real address. Every different label costs memory.
        route = getattr(request.scope.get("route"), "path", "unmatched")
        if route not in ("/healthz", "/readyz", "/metrics"):
            REQUESTS.labels(route, status).inc()
            SECONDS.labels(route).observe(time.perf_counter() - start)


@app.get("/healthz")
def healthz():
    """Is this copy alive? Never ask a database here: a restart would not repair it."""
    return {"status": "ok"}


@app.get("/readyz")
def readyz():
    """Can this copy serve users right now? This is the place to ask the database."""
    return {"status": "ready"}


@app.get("/metrics", include_in_schema=False)
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/")
def hello():
    return {"hello": "from myservice"}


@app.get("/broken")
def broken():
    """Try your alerts with this one, then delete it."""
    raise RuntimeError("broken on purpose")

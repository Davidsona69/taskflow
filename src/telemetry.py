"""Metrics, traces and logs that can be joined together.

Metrics say that something is wrong, traces say where, and logs say why. The trace_id is in both the traces
and the logs, so one slow request can be followed from one to the other.
"""

import json
import logging
import os
import time

from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from prometheus_client import Counter, Gauge, Histogram

REQUESTS = Counter(
    "http_requests_total", "HTTP requests", ["method", "route", "status"]
)
LATENCY = Histogram(
    "http_request_duration_seconds",
    "Time to answer a request",
    ["method", "route"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10),
)
CONNECTIONS_BUSY = Gauge(
    "db_connections_busy", "Database connections that a request is using right now"
)
CONNECTIONS_ALLOWED = Gauge(
    "db_connections_allowed", "Database connections this copy may have"
)
QUEUE_DEPTH = Gauge("taskflow_queue_depth", "Completion messages waiting")
DEAD_LETTERS = Gauge("taskflow_dead_letters", "Completion messages given up on")
COMPLETED = Counter("taskflow_completions_total", "Messages handled", ["result"])
COMPLETION_TIME = Histogram(
    "taskflow_completion_seconds",
    "Time from a user's click to the finished task",
    buckets=(0.1, 0.5, 1, 2.5, 5, 10, 20, 30, 45, 60, 120, 300),
)

NOT_COUNTED = {
    "/metrics",
    "/healthz",
    "/readyz",
}  # the cluster's own questions, not users'
log = logging.getLogger("taskflow.access")


async def measure_requests(request, call_next):
    """Count and time every request, and write one log line about it."""
    start = time.perf_counter()
    status = 500  # what the user gets if the next line raises an error
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        seconds = time.perf_counter() - start
        # The template "/tasks/{task_id}/complete", never the real path. Each different label value is a new
        # series in Prometheus, so a label with the id in it would grow without end.
        route = getattr(request.scope.get("route"), "path", "unmatched")
        if request.url.path not in NOT_COUNTED:
            REQUESTS.labels(request.method, route, status).inc()
            LATENCY.labels(request.method, route).observe(seconds)
            log.info(
                json.dumps(
                    {
                        "event": "request",
                        "method": request.method,
                        "path": request.url.path,
                        "status": status,
                        "ms": round(seconds * 1000),
                    }
                )
            )


class TraceIdFormatter(logging.Formatter):
    """Adds the current trace_id to every JSON log line."""

    def format(self, record: logging.LogRecord) -> str:
        line = super().format(record)
        context = trace.get_current_span().get_span_context()
        if context.is_valid and line.startswith("{"):
            return f'{{"trace_id": "{context.trace_id:032x}", {line[1:]}'
        return line


def set_up(service: str) -> None:
    """Configure logs, and send traces if OTEL_EXPORTER_OTLP_ENDPOINT says where to."""
    handler = logging.StreamHandler()
    handler.setFormatter(TraceIdFormatter("%(message)s"))
    logging.basicConfig(
        level=os.getenv("LOG_LEVEL", "INFO").upper(), handlers=[handler], force=True
    )
    provider = TracerProvider(
        resource=Resource.create(
            {
                "service.name": service,
                "service.version": os.getenv("APP_VERSION", "dev"),
                "deployment.environment": os.getenv("ENVIRONMENT", "dev"),
            }
        )
    )
    if endpoint := os.getenv("OTEL_EXPORTER_OTLP_ENDPOINT"):
        exporter = OTLPSpanExporter(endpoint=endpoint, insecure=True)
        provider.add_span_processor(BatchSpanProcessor(exporter))
    trace.set_tracer_provider(provider)

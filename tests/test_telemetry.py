"""What the monitoring relies on. None of it needs a database."""

import json
import logging

from fastapi.testclient import TestClient
from opentelemetry import trace

from src import main, telemetry

client = TestClient(main.app, raise_server_exceptions=False)


def series() -> set[str]:
    text = client.get("/metrics").text
    return {
        line.split(" ")[0]
        for line in text.splitlines()
        if line.startswith("http_requests_total")
    }


def test_ids_never_become_labels(monkeypatch):
    """A thousand tasks must not make a thousand series. That is what takes Prometheus down."""
    monkeypatch.setattr(main.queue, "rpush", lambda *args: 1)
    client.post("/tasks/1/complete")
    before = series()
    for task_id in range(2, 50):
        assert client.post(f"/tasks/{task_id}/complete").status_code == 202
    assert series() == before
    assert any(
        'route="/tasks/{task_id}/complete",status="202"' in name for name in before
    )


def test_unknown_addresses_share_one_series():
    client.get("/no-such-page-1")
    before = series()
    client.get("/no-such-page-2")
    assert series() == before


def test_health_checks_are_not_counted_as_users():
    client.get("/healthz")
    assert not any("healthz" in name for name in series())


def test_a_crash_is_counted_as_an_error(monkeypatch):
    def crash(*args):
        raise RuntimeError("bug")

    monkeypatch.setattr(main.queue, "rpush", crash)
    client.post("/tasks/1/complete")
    assert any('status="500"' in name for name in series())


def test_log_lines_carry_the_trace_id():
    record = logging.makeLogRecord({"msg": json.dumps({"event": "x"})})
    formatter = telemetry.TraceIdFormatter("%(message)s")
    assert json.loads(formatter.format(record)) == {"event": "x"}
    with trace.get_tracer("test").start_as_current_span("request") as span:
        line = json.loads(formatter.format(record))
    assert line == {
        "trace_id": f"{span.get_span_context().trace_id:032x}",
        "event": "x",
    }

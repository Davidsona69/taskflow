"""Tests that need a real PostgreSQL. CI starts one; locally they are skipped without DATABASE_URL."""

import os

import pytest
from fastapi.testclient import TestClient

from src import main, migrate

pytestmark = pytest.mark.skipif(
    "DATABASE_URL" not in os.environ,
    reason="set DATABASE_URL to run the database tests",
)


@pytest.fixture
def client():
    migrate.run("before", os.environ["DATABASE_URL"])
    with TestClient(main.app) as client:  # entering the context runs the startup hook
        with main.cursor() as cur:
            cur.execute("TRUNCATE tasks RESTART IDENTITY")
        yield client


def test_a_created_task_is_listed(client):
    created = client.post("/tasks", json={"title": "write the runbook"})
    assert created.status_code == 201
    assert created.json() == {"id": 1, "title": "write the runbook", "done": False}
    assert client.get("/tasks").json() == [created.json()]


def test_tasks_can_be_filtered_by_done(client):
    client.post("/tasks", json={"title": "open"})
    client.post("/tasks", json={"title": "closed", "done": True})
    assert [t["title"] for t in client.get("/tasks?done=true").json()] == ["closed"]
    assert [t["title"] for t in client.get("/tasks?done=false").json()] == ["open"]


def test_a_long_list_comes_in_pages(client):
    for n in range(1, 6):
        client.post("/tasks", json={"title": f"task {n}"})
    first = client.get("/tasks?limit=2").json()
    assert [t["id"] for t in first] == [5, 4]
    second = client.get(f"/tasks?limit=2&before={first[-1]['id']}").json()
    assert [t["id"] for t in second] == [3, 2]
    assert client.get("/tasks?limit=1000000").status_code == 422


def test_a_task_without_a_title_is_refused(client):
    assert client.post("/tasks", json={"done": True}).status_code == 422
    assert client.get("/tasks").json() == []


def test_readyz_is_ok_when_the_database_answers(client):
    assert client.get("/readyz").status_code == 200

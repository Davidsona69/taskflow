from fastapi.testclient import TestClient

from src.main import app

client = TestClient(app, raise_server_exceptions=False)


def test_the_cluster_can_ask_how_we_are():
    assert client.get("/healthz").json() == {"status": "ok"}
    assert client.get("/readyz").status_code == 200


def test_hello():
    assert client.get("/").json() == {"hello": "from myservice"}


def test_errors_are_counted():
    client.get("/broken")
    metrics = client.get("/metrics").text
    assert 'http_requests_total{route="/broken",status="500"}' in metrics

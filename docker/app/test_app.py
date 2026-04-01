"""Tests for the sample Flask app."""

import pytest

import app as app_module


@pytest.fixture(autouse=True)
def reset_items():
    """Restore predictable in-memory state between tests."""
    app_module._items[:] = [
        {"id": 1, "name": "Widget A", "created_at": "2024-01-01T00:00:00Z"},
        {"id": 2, "name": "Widget B", "created_at": "2024-01-02T00:00:00Z"},
    ]
    app_module._next_id = 3


@pytest.fixture
def client():
    app_module.app.config["TESTING"] = True
    with app_module.app.test_client() as c:
        yield c


def test_metric_endpoint_normalizes_item_ids():
    assert app_module._metric_endpoint("/api/items/42") == "/api/items/<id>"
    assert app_module._metric_endpoint("/health") == "/health"
    assert app_module._metric_endpoint("/api/items") == "/api/items"


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    data = r.get_json()
    assert data["status"] == "healthy"
    assert "timestamp" in data


def test_metrics(client):
    r = client.get("/metrics")
    assert r.status_code == 200
    assert b"http_requests_total" in r.data


def test_list_items(client):
    r = client.get("/api/items")
    assert r.status_code == 200
    data = r.get_json()
    assert data["count"] == 2


def test_get_item(client):
    r = client.get("/api/items/1")
    assert r.status_code == 200
    assert r.get_json()["name"] == "Widget A"


def test_get_item_not_found(client):
    r = client.get("/api/items/999")
    assert r.status_code == 404


def test_create_item(client):
    r = client.post("/api/items", json={"name": "New"})
    assert r.status_code == 201
    data = r.get_json()
    assert data["name"] == "New"
    assert data["id"] == 3


def test_create_item_requires_name(client):
    r = client.post("/api/items", json={})
    assert r.status_code == 400


def test_env_info(client):
    r = client.get("/api/env")
    assert r.status_code == 200
    assert "environment" in r.get_json()

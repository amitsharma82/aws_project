"""
Sample Flask application for the AWS DevOps Blueprint.

Exposes:
  GET /health      — ALB health check endpoint
  GET /metrics     — Prometheus metrics (via prometheus_client)
  GET /api/items   — Sample API endpoint
  POST /api/items  — Create an item (in-memory store for this demo)
"""

import os
import logging
import time
from datetime import datetime, timezone

from flask import Flask, jsonify, request
from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST

# ---------------------------------------------------------------------------
# Logging — structured, one line per request
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# App
# ---------------------------------------------------------------------------
app = Flask(__name__)

# ---------------------------------------------------------------------------
# Prometheus metrics
# ---------------------------------------------------------------------------
REQUEST_COUNT = Counter(
    "http_requests_total",
    "Total HTTP request count",
    ["method", "endpoint", "http_status"],
)

REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency",
    ["method", "endpoint"],
    buckets=[0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0],
)

# ---------------------------------------------------------------------------
# In-memory item store (replace with DB calls in a real app)
# ---------------------------------------------------------------------------
_items: list[dict] = [
    {"id": 1, "name": "Widget A", "created_at": "2024-01-01T00:00:00Z"},
    {"id": 2, "name": "Widget B", "created_at": "2024-01-02T00:00:00Z"},
]
_next_id = 3


def _metric_endpoint(path: str) -> str:
    """Normalize dynamic path segments so Prometheus label cardinality stays bounded."""
    if path.startswith("/api/items/") and len(path) > len("/api/items/"):
        rest = path[len("/api/items/") :]
        if rest.isdigit():
            return "/api/items/<id>"
    return path


# ---------------------------------------------------------------------------
# Middleware — record latency and request count
# ---------------------------------------------------------------------------
@app.before_request
def start_timer():
    request.start_time = time.time()


@app.after_request
def record_metrics(response):
    latency = time.time() - request.start_time
    ep = _metric_endpoint(request.path)
    REQUEST_COUNT.labels(
        method=request.method,
        endpoint=ep,
        http_status=response.status_code,
    ).inc()
    REQUEST_LATENCY.labels(
        method=request.method,
        endpoint=ep,
    ).observe(latency)
    return response


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------

@app.route("/health")
def health():
    """ALB health check — returns 200 when the process is healthy."""
    return jsonify({
        "status": "healthy",
        "timestamp": datetime.now(timezone.utc).isoformat(),
    }), 200


@app.route("/metrics")
def metrics():
    """Prometheus metrics scrape endpoint."""
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


@app.route("/api/items", methods=["GET"])
def list_items():
    """Return all items."""
    logger.info("GET /api/items count=%d", len(_items))
    return jsonify({"items": _items, "count": len(_items)}), 200


@app.route("/api/items/<int:item_id>", methods=["GET"])
def get_item(item_id):
    """Return a single item by ID."""
    item = next((i for i in _items if i["id"] == item_id), None)
    if not item:
        logger.warning("Item %d not found", item_id)
        return jsonify({"error": "Item not found"}), 404
    return jsonify(item), 200


@app.route("/api/items", methods=["POST"])
def create_item():
    """Create a new item."""
    global _next_id

    data = request.get_json(silent=True)
    if not data or "name" not in data:
        return jsonify({"error": "Field 'name' is required"}), 400

    name = str(data["name"]).strip()
    if not name:
        return jsonify({"error": "Name cannot be empty"}), 400

    item = {
        "id": _next_id,
        "name": name,
        "created_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }
    _items.append(item)
    _next_id += 1

    logger.info("Created item id=%d name=%s", item["id"], item["name"])
    return jsonify(item), 201


@app.route("/api/env")
def env_info():
    """Return non-sensitive environment metadata (useful for debugging)."""
    return jsonify({
        "environment": os.getenv("APP_ENV", "unknown"),
        "version": os.getenv("APP_VERSION", "dev"),
        "region": os.getenv("AWS_REGION", "local"),
    }), 200


# ---------------------------------------------------------------------------
# Entry point (gunicorn takes over in the container)
# ---------------------------------------------------------------------------
if __name__ == "__main__":
    port = int(os.getenv("PORT", 5000))
    debug = os.getenv("FLASK_DEBUG", "false").lower() == "true"
    app.run(host="0.0.0.0", port=port, debug=debug)

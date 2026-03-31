# Multi-stage build:
#   Stage 1 (builder) — installs Python dependencies into a venv
#   Stage 2 (runtime) — minimal image, non-root user, no build tools

# ---- Builder ---------------------------------------------------------------
FROM python:3.12-slim AS builder

WORKDIR /build

# Install dependencies into an isolated venv (not system Python)
COPY requirements.txt .
RUN python -m venv /opt/venv && \
    /opt/venv/bin/pip install --no-cache-dir --upgrade pip && \
    /opt/venv/bin/pip install --no-cache-dir -r requirements.txt

# ---- Runtime ---------------------------------------------------------------
FROM python:3.12-slim AS runtime

# Security: run as non-root
RUN groupadd --gid 1000 appuser && \
    useradd  --uid 1000 --gid 1000 --no-create-home appuser

WORKDIR /app

# Copy only the venv from the builder (no gcc, pip, or cache)
COPY --from=builder /opt/venv /opt/venv

# Copy application code
COPY app.py .

# Ensure venv binaries are on PATH
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=5000

# Create log directory with correct permissions
RUN mkdir -p /var/log/app && chown appuser:appuser /var/log/app

USER appuser

EXPOSE 5000

# Health check — Docker and ECS will mark container unhealthy if /health fails
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:5000/health')"

# Gunicorn: 2 workers per CPU core, access log to stdout
CMD ["gunicorn", "--bind", "0.0.0.0:5000", "--workers", "2", \
     "--access-logfile", "-", "--error-logfile", "-", \
     "--log-level", "info", "app:app"]

# Multi-stage Dockerfile for INSACOG DataHub Django / Channels / Celery backend
FROM python:3.9.21-slim-bookworm AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    libffi-dev \
    libssl-dev \
    zlib1g-dev \
    libjpeg62-turbo-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /wheels

COPY docker/backend/requirements-web.txt /tmp/requirements-web.txt

RUN pip install --upgrade "pip<24" "setuptools==57.5.0" "wheel==0.38.4" "Cython==0.29.24" && \
    pip wheel --no-cache-dir --wheel-dir /wheels -r /tmp/requirements-web.txt


FROM python:3.9.21-slim-bookworm AS runtime

ARG APP_UID=1000
ARG APP_GID=1000

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DJANGO_SETTINGS_MODULE=nibmg_sars.settings

RUN apt-get update && apt-get install -y --no-install-recommends \
    libffi8 \
    libssl3 \
    zlib1g \
    libjpeg62-turbo \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd -g "${APP_GID}" appuser \
    && useradd -m -u "${APP_UID}" -g "${APP_GID}" -s /bin/sh appuser

WORKDIR /app

COPY --from=builder /wheels /wheels
COPY docker/backend/requirements-web.txt /tmp/requirements-web.txt
RUN pip install --no-cache-dir --no-index --find-links=/wheels -r /tmp/requirements-web.txt && \
    rm -rf /wheels /tmp/requirements-web.txt

COPY --chown=${APP_UID}:${APP_GID} backend/ /app/
COPY --chown=${APP_UID}:${APP_GID} docker/backend/entrypoint.sh /entrypoint.sh
RUN chmod 0755 /entrypoint.sh

# Pre-generate Django migrations and collect static assets during image build
# so the container can run with read_only: true in production.
RUN mkdir -p /app/static_built /app/static /app/media /data/db && \
    SECRET_KEY=build-only-secret \
    DEBUG=False \
    BASE_URL=insacog/ \
    DJANGO_DB_PATH=/tmp/build.sqlite3 \
    python manage.py makemigrations accounts sequences --noinput && \
    SECRET_KEY=build-only-secret \
    DEBUG=False \
    BASE_URL=insacog/ \
    DJANGO_DB_PATH=/tmp/build.sqlite3 \
    python manage.py collectstatic --noinput && \
    cp -a /app/static/. /app/static_built/ && \
    rm -f /tmp/build.sqlite3 && \
    chown -R ${APP_UID}:${APP_GID} /app /data

EXPOSE 8000

USER appuser

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request, sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/insacog/api/health/', timeout=3).status == 200 else 1)"

ENTRYPOINT ["/entrypoint.sh"]
CMD ["daphne", "-b", "0.0.0.0", "-p", "8000", "nibmg_sars.asgi:application"]

# projectmem - insacog-datahub

_Last updated: 2026-12-04_

## Project purpose
Replace this placeholder with a concise description of what this project does, who it serves, and the main technologies or runtime assumptions.

## Recent issues
- No issues logged yet.

## Decisions
- Scope all cookies to Path=/insacog/ across Django (SESSION_COOKIE_PATH, CSRF_COOKIE_PATH, c_uid JWT cookie in login.py) and @nuxtjs/auth with Secure and SameSite=Lax flags controlled by COOKIE_SECURE
- Isolate SQLite DB at ./data/db/db.sqlite3 via DJANGO_DB_PATH outside MEDIA_ROOT and enforce Nginx 403 on /insacog/media/(database|Uploaded_data|Analysis)/ and *.sqlite*/db
- Block external access (HTTP 403) to /insacog/wsa/backend/ in Internal Nginx because BackendConsumer is unauthenticated and reserved for internal Snakemake callbacks
- Use lean docker/backend/requirements-web.txt for Python 3.9 web and Celery containers while keeping full bioinformatics CLI packages in backend/requirements.txt, and build Nuxt 2.15.8 SSR on Node 16
- Serve insacog-datahub natively under /insacog/ with Anubis v1.28.2 (127.0.0.1:8003:8923, since 8002 is used by fibroscape-anubis; BASE_PREFIX=/insacog, STRIP_BASE_PREFIX=false) -> Internal Nginx 1.30-alpine -> Nuxt 2 SSR (3002) + Django 3.2/Daphne ASGI (8000) + Celery + Redis 7 on isolated...

## Notes
- Nested Git repos backend/ (sars-backend) and frontend/ (sars-frontend) are preserved untouched; do not run git init at portal root
- Django app migrations/ are gitignored in backend/.gitignore and generated at Docker image build time (makemigrations accounts sequences) with runtime migrate run by Daphne entrypoint
- Removed unsafe eval(os.getenv('DEBUG')) calls in settings.py and tasks.py, replaced ALLOWED_HOSTS=['*'] with env-driven list, and guarded missing umami/ in frontend JS
- Backend Docker image uses python:3.9.21-slim-bookworm; root .dockerignore excludes nested .env/.git/data; Nginx adds /insacog/download/ alias and uses ordinary prefix locations for /insacog/media/ and /insacog/ so ~* 403 rules take precedence over ^~
- Replaced removed vee-validate imports in frontend/components/form-controls/username-form-control.vue and password-form-control.vue with native Vue validation preserving existing rules and input event payloads
- Frontend container runs node node_modules/.bin/nuxt start (avoiding npm writes to /home/node/.npm under read_only: true) and copies store/ into runtime image for @nuxtjs/auth
- ALLOWED_HOSTS and CSRF_TRUSTED_ORIGINS must include host.docker.internal so Gatus health probes via host Nginx succeed instead of returning Django DisallowedHost HTTP 400
- Internal Nginx runs as non-root UID:GID 1000:1000 on port 8080 with custom docker/nginx/nginx.conf (pid /tmp/nginx.pid) and cap_drop: [ALL] (no cap_add) so data/nginx-cache and data/nginx-logs are owned by host user 1000:1000 instead of UID 101

## Key files
- `login.py`
- `./data/db/db.sqlite3`
- `backend/requirements.txt`
- `docker/backend/requirements-web.txt`
- `backend/.gitignore`
- `settings.py`
- `tasks.py`
- `.env/.git`
- `password-form-control.vue`
- `frontend/components/form-controls/username-form-control.vue`
- `node_modules/.bin`
- `/home/node/.npm`
- `/tmp/nginx.pid`
- `docker/nginx/nginx.conf`

## Open questions
- None logged yet.

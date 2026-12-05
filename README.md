# INSACOG DataHub

National genomic surveillance portal for the Indian SARS-CoV-2 Genomics Consortium (INSACOG), maintained at the National Institute of Biomedical Genomics (NIBMG).

This portal runs isolated behind the shared outer Nginx reverse proxy at `https://research.nibmg.ac.in/insacog/` using `.env` as the single source of truth.

---

## Traffic & Network Architecture

```text
Outer Host Nginx (portals.d/insacog-datahub.conf, maintenance/insacog-datahub.html + .flag)
  └─ proxy_pass http://127.0.0.1:${HTTP_PORT}   (no prefix strip; WebSocket upgrade on /insacog/wsa/)
       └─ Anubis (ghcr.io/techarohq/anubis:v1.28.2, 127.0.0.1:${HTTP_PORT}:8923, BASE_PREFIX=/insacog, STRIP_BASE_PREFIX=false)
            └─ Internal Nginx (nginx:1.30-alpine, :80 on insacog-datahub-network)
                 ├─ /insacog/health, /insacog/api/health/ -> http://backend:8000 (Django JSON health)
                 ├─ /insacog/api/                         -> http://backend:8000 (Daphne ASGI; auth rate-limited)
                 ├─ /insacog/admin/                       -> http://backend:8000 (rate-limited)
                 ├─ /insacog/wsa/backend/                 -> 403 Forbidden (internal Snakemake webhook only)
                 ├─ /insacog/wsa/                         -> http://backend:8000 (Django Channels WebSockets)
                 ├─ /insacog/static/                      -> /app/static/ (shared :ro volume)
                 ├─ /insacog/media/{database,Uploaded_data,Analysis}/ & *.sqlite*/db -> 403 Forbidden
                 ├─ /insacog/media/                       -> /app/media/ (:ro bind mount)
                 ├─ /insacog/_nuxt/                       -> http://frontend:3002 (cached in data/nginx-cache)
                 └─ /insacog/                             -> http://frontend:3002 (Nuxt 2 SSR)
```

All services run on the isolated bridge network `insacog-datahub-network` with `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, `mem_limit`, and `pids_limit`. Only `anubis` binds to host loopback (`127.0.0.1:${HTTP_PORT:-8003}:8923`).

---

## Repository Layout

> **Git Submodules:** `backend/` (`sars-backend`) and `frontend/` (`sars-frontend`) are wired as Git submodules tracking their respective `master` branches.

### Cloning & Updating with Submodules

```bash
# Clone the superproject along with backend and frontend submodules
git clone --recurse-submodules git@github.com:NKB-Lab/INSACOG-DataHub.git

# Pull updates for the superproject and submodules
git pull --recurse-submodules

# Initialize/update submodules if cloned without --recurse-submodules
git submodule update --init --recursive
```

| Path | Purpose |
| :--- | :--- |
| `backend/` | Django 3.2.12 + DRF + Channels 3 + Celery 5.2 API, WebSocket consumers, and Snakemake workflow |
| `frontend/` | Nuxt 2.15.8 SSR web application (`@nuxtjs/auth`, Buefy, Vuesax, ECharts) |
| `docker/backend/` | Multi-stage Python 3.9 Dockerfile, `requirements-web.txt`, and `entrypoint.sh` |
| `docker/frontend/` | Multi-stage Node 16 Dockerfile for Nuxt 2 SSR |
| `docker/nginx/` | Internal Nginx config (`default.conf`), outer host snippet (`host-nginx-snippet.conf`), and static 503 page (`maintenance.html`) |
| `docker-compose.yml` | Hardened multi-container stack (`anubis`, `nginx`, `frontend`, `backend`, `celery`, `redis`) |
| `scripts/sync-host-nginx.sh` | Generates regular files in outer Nginx `portals.d/` and `maintenance/` using `.env` |
| `scripts/check-production.sh` | Validates `.env`, directory permissions, Compose config, container states, and HTTP probes |
| `.env.example` | Documented environment variable template (copy to `.env`, never commit `.env`) |
| `data/` | Host-persisted runtime state (`db/`, `media/`, `nginx-cache/`, `nginx-logs/`) with `0755` permissions |
| `AGENTS.md`, `CLAUDE.md`, `.projectmem/` | Agentic AI instructions, guardrails, and persistent `projectmem` decision/issue history |

---

## Configuration (`.env` & `HTTP_PORT`)

1. Copy `.env.example` to `.env` and lock permissions (`chmod 600 .env`):
   ```bash
   cp .env.example .env
   chmod 600 .env
   ```
2. Generate strong secrets in `.env`:
   - `SECRET_KEY`: `python3 -c "import secrets; print(secrets.token_urlsafe(50))"`
   - `ANUBIS_ED25519_PRIVATE_KEY_HEX`: `openssl rand -hex 32`
3. Verify `HTTP_PORT=8003` (or another free loopback port on `127.0.0.1`) and HTTPS cookie flags (`DEBUG=False`, `ANUBIS_COOKIE_SECURE=true`, `ANUBIS_COOKIE_PARTITIONED=true`, `COOKIE_SECURE=true`).

---

## Deployment & Outer-Nginx Sync

Build and start the stack:

```bash
docker compose config -q
docker compose up -d --build
```

Sync the outer host Nginx snippet and static 503 maintenance page (never use symlinks):

```bash
./scripts/sync-host-nginx.sh
# or custom target directories:
./scripts/sync-host-nginx.sh /etc/nginx/portals.d /var/www/maintenance
# or from the parent NIBMG_RESEARCH_PORTALS repo:
pixi run infra-sync-portals
```

Reload host Nginx after verifying syntax (`sudo nginx -t && sudo systemctl reload nginx`).

---

## 503 Maintenance Toggle

To put `/insacog/` into maintenance mode without stopping containers:

```bash
sudo touch /var/www/maintenance/insacog-datahub.flag
```

To restore normal traffic:

```bash
sudo rm -f /var/www/maintenance/insacog-datahub.flag
```

---

## Production Readiness Checks

Run the verification script after starting or updating containers:

```bash
./scripts/check-production.sh
```

It validates `.env` secrets and HTTPS cookie flags, prints the active `HTTP_PORT`, ensures `data/` and `.projectmem/` permissions are never world-writable (`777`/`666`), runs `docker compose config -q`, verifies all 6 containers are running, and probes `/insacog/health` (`200`), `/insacog/api/health/` (`200`), `/insacog/wsa/backend/` (`403`), and `/insacog/media/database/db.sqlite3` (`403`).

---

## Local Development Commands

### Backend (Python 3.9)
```bash
cd backend
python3.9 -m venv .venv && source .venv/bin/activate
pip install -r ../docker/backend/requirements-web.txt
python manage.py migrate
daphne -b 127.0.0.1 -p 8000 nibmg_sars.asgi:application
```

### Frontend (Node 16)
```bash
cd frontend
npm ci
ROUTER_BASE=/insacog/ BASE_URL=/insacog/api COOKIE_SECURE=false npm run dev
```

---

## Agentic AI & `projectmem`

This repository is configured for agentic AI workflows:
- Read [AGENTS.md](./AGENTS.md) and [CLAUDE.md](./CLAUDE.md) before modifying code.
- `projectmem` alias: `insacog-datahub` (`pjm brief`, `pjm show`, `pjm export --claude-md`).
- Keep `.projectmem/events.jsonl` tracked in Git while ignoring `.projectmem/watch.pid`, `.projectmem/watch.log`, and `.projectmem/structure.json`.

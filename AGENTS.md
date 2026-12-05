# AGENTS.md

<!-- >>> projectmem bridge >>> -->
## projectmem (MANDATORY)

This project uses projectmem for persistent memory + workflow rules.

This project is registered with projectmem as **insacog-datahub**.
Pass `project="insacog-datahub"` on any projectmem tool call.

SESSION START — call `start_session()` once, BEFORE answering ANY
question about this project. It returns the project's mandatory
workflow rules, the memory summary and the current plan in one
response. Do NOT answer from conversation history or by re-reading
package.json / README / source files. Call `get_project_map()` only
when the file layout matters.

BEFORE modifying ANY file:
  - Call `precheck_file(file_path)` — check failure history first.

DURING work — use MCP write tools, NEVER edit `.projectmem/`
files directly via filesystem write:
  - On a bug discovery → `log_issue(summary, location)`.
  - After each fix attempt → `record_attempt(summary, outcome, issue_id)`.
  - After confirmation → `record_fix(summary, issue_id)`.
    Pass the id `log_issue` returned: while several issues are open,
    both calls are refused without it.
  - On a design choice → `add_decision(summary)`.
  - On a gotcha / setup detail → `add_note(summary)`.
  - When a new decision REPLACES an older one → pass
    `supersedes="<old event id>"` to `add_decision`. The log stays
    append-only; the old decision is tagged retired and drops out of
    summary.md, so the summary never shows two answers to the same
    question. add_decision replies with each decision's id;
    search_events(query) finds older ones.

Editing `.projectmem/summary.md` or `.projectmem/PROJECT_MAP.md`
directly bypasses event logging and breaks audit replay. The
summary file regenerates from `events.jsonl` automatically — write
via the MCP tools and the summary will follow.

Do not re-scan source files when MCP tools can give you the same
answer for a fraction of the tokens a re-scan costs. This is not optional.
<!-- <<< projectmem bridge <<< -->

## Portal Overview

`insacog-datahub` is the **INSACOG DataHub** genomic surveillance portal (NIBMG), served natively under the `/insacog/` sub-route (`https://research.nibmg.ac.in/insacog/`).

### Traffic & Container Architecture

```text
Outer Host Nginx (portals.d/insacog-datahub.conf, maintenance/insacog-datahub.html + .flag)
  └─ proxy_pass http://127.0.0.1:${HTTP_PORT}   (no prefix strip; WS upgrade on /insacog/wsa/)
       └─ Anubis (ghcr.io/techarohq/anubis:v1.28.2, 127.0.0.1:${HTTP_PORT}:8923, BASE_PREFIX=/insacog, STRIP_BASE_PREFIX=false)
            └─ Internal Nginx (nginx:1.30-alpine, :80 on insacog-datahub-network)
                 ├─ /insacog/health, /insacog/api/health/ -> backend:8000 (Django JSON health)
                 ├─ /insacog/api/                         -> backend:8000 (Daphne ASGI)
                 ├─ /insacog/admin/                       -> backend:8000
                 ├─ /insacog/wsa/backend/                 -> 403 Forbidden
                 ├─ /insacog/wsa/                         -> backend:8000 (Channels WebSockets)
                 ├─ /insacog/static/                      -> /app/static/ (:ro volume)
                 ├─ /insacog/media/{database,Uploaded_data,Analysis}/ & *.sqlite*/db -> 403 Forbidden
                 ├─ /insacog/media/                       -> /app/media/ (:ro bind mount)
                 ├─ /insacog/_nuxt/                       -> frontend:3002 (cached)
                 └─ /insacog/                             -> frontend:3002 (Nuxt 2.15.8 SSR)
```

## Repository Layout

| Path | Purpose | Notes |
| :--- | :--- | :--- |
| `backend/` | Django 3.2.12 + DRF + Channels 3 + Celery 5.2 + Snakemake | Independent Git repo (`sars-backend`) |
| `frontend/` | Nuxt 2.15.8 SSR (`@nuxtjs/auth`, Buefy, Vuesax, ECharts) | Independent Git repo (`sars-frontend`) |
| `docker/backend/` | Python 3.9 multi-stage image, `requirements-web.txt`, `entrypoint.sh` | Generates migrations + `collectstatic` at build |
| `docker/frontend/` | Node 16 multi-stage image for Nuxt 2 SSR | Runs as non-root `node` on port `3002` |
| `docker/nginx/` | `default.conf`, `host-nginx-snippet.conf`, `maintenance.html` | Internal + outer Nginx routing & 503 page |
| `scripts/sync-host-nginx.sh` | Syncs outer Nginx snippet + maintenance HTML from `.env` | Writes regular files (never symlinks) |
| `scripts/check-production.sh` | Pre-flight & runtime verification script | Checks `.env`, perms, Compose, probes |
| `data/` | Persistent runtime state (`db/`, `media/`, `nginx-cache/`, `nginx-logs/`) | Must remain `0755` (never `777`) |
| `.projectmem/` | Persistent agentic memory (`events.jsonl` tracked in Git) | Dir `0755`, files `0644` |

## Port & Routing Map

- **Host loopback port:** `127.0.0.1:${HTTP_PORT:-8003}` -> `anubis:8923` (single entrypoint; never expose internal containers on `0.0.0.0`).
- **Internal network:** `insacog-datahub-network` (isolated Docker bridge).
- **WebSockets:** `/insacog/wsa/frontend/` and `/insacog/wsa/queryhub/` (proxied with `Upgrade`/`Connection` and `3600s` timeout). `/insacog/wsa/backend/` is explicitly blocked (`403`) externally.
- **Health endpoints:** `/insacog/health` and `/insacog/api/health/` return unauthenticated JSON (`200`).

## Security & Operational Guardrails

1. **Nested Git repos:** `backend/` and `frontend/` are separate Git repositories. Never run `git init` at the portal root.
2. **Never commit secrets:** Keep `.env` untracked; document variables in `.env.example`.
3. **Never bind `0.0.0.0`:** Only `anubis` publishes `127.0.0.1:${HTTP_PORT}:8923`.
4. **Hardened containers:** Keep `read_only: true`, `cap_drop: [ALL]`, `no-new-privileges:true`, pinned image tags (no `:latest`), `mem_limit`, `pids_limit`, non-root users, and `HEALTHCHECK` on every service.
5. **Cookie scoping:** Keep Django (`SESSION_COOKIE_PATH`, `CSRF_COOKIE_PATH`, `c_uid` JWT cookie) and `@nuxtjs/auth` cookies scoped to `Path=/insacog/` with `Secure` and `SameSite=Lax`.
6. **File permissions:** Keep `data/` and `.projectmem/` directories `0755` and `.projectmem/*` files `0644` (never `777` or `666`).
7. **Sync outer Nginx cleanly:** Always use `./scripts/sync-host-nginx.sh` (or `pixi run infra-sync-portals`), which writes regular files rather than symlinks.

## Legacy Stack Quirks & Gotchas

- **Runtime versions:** Backend targets **Python 3.9** (`Django==3.2.12`); frontend targets **Node 16** (`nuxt==2.15.8`). Do not upgrade either blindly without testing dependencies.
- **Lean vs. full Python requirements:** Web/Celery containers install `docker/backend/requirements-web.txt`; heavy bioinformatics pipeline tools (`snakemake`, `pangolin`, `pysam`, etc.) remain in `backend/requirements.txt`.
- **Migrations:** `backend/*/migrations/` are gitignored in `backend/.gitignore`, so `docker/backend/Dockerfile` runs `makemigrations accounts sequences` at build time and `entrypoint.sh` runs `migrate` on Daphne startup.
- **SQLite isolation:** Production DB lives at `/data/db/db.sqlite3` (`./data/db/db.sqlite3`) via `DJANGO_DB_PATH`, outside `MEDIA_ROOT`, with Nginx `403` rules on `database/`, `Uploaded_data/`, `Analysis/`, and `*.sqlite*`.
- **Umami & cookies guards:** `frontend/store/user-info-store.js` and `frontend/pages/my_data.vue` guard optional `umami` and `$cookies` calls so missing analytics scripts never break login/logout/export.

## Validation Commands

```bash
# Validate Compose configuration
docker compose config -q

# Test outer-Nginx sync into a temp directory
./scripts/sync-host-nginx.sh /tmp/test-sync/portals.d /tmp/test-sync/maintenance

# Run full production readiness & HTTP probe checks
./scripts/check-production.sh

# Inspect projectmem summary / briefing
pjm brief
pjm show
```

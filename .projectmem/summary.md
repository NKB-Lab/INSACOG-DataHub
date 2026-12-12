# projectmem - insacog-datahub

_Last updated: 2026-12-12_

## Project purpose
Replace this placeholder with a concise description of what this project does, who it serves, and the main technologies or runtime assumptions.

## Recent issues
- No issues logged yet.

## Decisions
- Add rootless Podman support via docker-compose.podman.yml (userns_mode: keep-id on nginx, backend, celery), CMD-SHELL healthchecks for backend and frontend in docker-compose.yml (avoiding OCI HEALTHCHECK stripping and Podman 4.x CMD word-splitting), and runtime-aware scripts/manage.sh while...
- Added explicit Compose healthcheck blocks for backend and frontend in docker-compose.yml so rootless Podman OCI builds satisfy depends_on: condition: service_healthy.
- Enabled Nuxt build.extractCSS: true and added robots, og:locale, og:image:width/height (1200x630), canonical, and WebSite JSON-LD in frontend/nuxt.config.js (cutting SSR HTML from 875 KB to 58 KB); enabled gzip and unauthenticated micro-caching on /insacog/ in docker/nginx/default.conf...

## Notes
- On rootless Podman, use ./scripts/manage.sh (or docker compose -f docker-compose.yml -f docker-compose.podman.yml) so host bind mounts (data/db, data/media, data/nginx-cache, data/nginx-logs) remain writable by non-root UID 1000 without chown or 777; scripts/check-production.sh auto-detects...

## Key files
- `docker-compose.yml`
- `docker-compose.podman.yml`
- `scripts/manage.sh`
- `scripts/check-production.sh`
- `./scripts/manage.sh`
- `docker/nginx/default.conf`
- `frontend/nuxt.config.js`
- `docker/anubis/botPolicies.yaml`

## Open questions
- None logged yet.

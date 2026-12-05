# Multi-stage Dockerfile for INSACOG DataHub Nuxt 2 SSR frontend
FROM node:16.20.2-alpine AS builder

WORKDIR /app

COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci

COPY frontend/ ./

ARG ROUTER_BASE=/insacog/
ARG BASE_URL=/insacog/api
ARG INTERNAL_API_URL=http://backend:8000/insacog/api
ARG WS_BASE_URL=
ARG COOKIE_SECURE=true

ENV NODE_ENV=production \
    ROUTER_BASE=${ROUTER_BASE} \
    BASE_URL=${BASE_URL} \
    INTERNAL_API_URL=${INTERNAL_API_URL} \
    WS_BASE_URL=${WS_BASE_URL} \
    COOKIE_SECURE=${COOKIE_SECURE}

RUN npm run build


FROM node:16.20.2-alpine AS runtime

WORKDIR /app

ARG ROUTER_BASE=/insacog/
ARG BASE_URL=/insacog/api
ARG INTERNAL_API_URL=http://backend:8000/insacog/api
ARG WS_BASE_URL=
ARG COOKIE_SECURE=true

ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3002 \
    ROUTER_BASE=${ROUTER_BASE} \
    BASE_URL=${BASE_URL} \
    INTERNAL_API_URL=${INTERNAL_API_URL} \
    WS_BASE_URL=${WS_BASE_URL} \
    COOKIE_SECURE=${COOKIE_SECURE}

COPY --from=builder --chown=node:node /app/package.json ./package.json
COPY --from=builder --chown=node:node /app/nuxt.config.js ./nuxt.config.js
COPY --from=builder --chown=node:node /app/node_modules ./node_modules
COPY --from=builder --chown=node:node /app/.nuxt ./.nuxt
COPY --from=builder --chown=node:node /app/static ./static
COPY --from=builder --chown=node:node /app/store ./store

EXPOSE 3002

USER node

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "require('http').get('http://127.0.0.1:3002/insacog/', (r) => process.exit(r.statusCode === 200 ? 0 : 1)).on('error', () => process.exit(1))"

CMD ["node", "node_modules/.bin/nuxt", "start"]

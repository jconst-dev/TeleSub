# syntax=docker/dockerfile:1
# Production image of the TeleSub web app (Next.js standalone output).
# BACKEND_URL is read at runtime by the /api proxy route, so one image works
# against any backend address.

ARG NODE_VERSION=22
FROM docker.io/library/node:${NODE_VERSION}-slim AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund

FROM deps AS build
ENV NEXT_TELEMETRY_DISABLED=1
COPY . .
RUN npm run build

FROM docker.io/library/node:${NODE_VERSION}-slim
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
COPY --from=build --chown=node:node /app/.next/standalone ./
COPY --from=build --chown=node:node /app/.next/static ./.next/static
COPY --from=build --chown=node:node /app/client-ip.cjs ./client-ip.cjs
USER node
EXPOSE 3000
HEALTHCHECK --interval=15s --timeout=5s --start-period=20s --retries=5 \
  CMD node -e "fetch('http://127.0.0.1:3000/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
# client-ip.cjs pins X-Forwarded-For to a trusted value (TRUSTED_PROXY_HOPS).
CMD ["node", "--require", "./client-ip.cjs", "server.js"]

# ADR 0001: Keep a Rails modular monolith with a separate Next.js UI

- Status: accepted
- Date: 2026-12

## Context

The original challenge had two repositories: a Rails API and a Next.js
front end. v1 needs authentication, billing, background jobs and reports,
operated by a small team.

## Decision

Keep one Rails application (api_only). Domain logic lives in services, and
PostgreSQL is the only stateful dependency: Solid Queue and Solid Cache use
the same database. The Next.js app moves into `frontend/` in the same
repository and reaches the API through its own server-side `/api` proxy.

## Consequences

- One database to back up, and no Redis or broker to operate.
- The browser sees a single origin, so cookies are first-party and CORS is
  closed.
- Jobs and web requests share the PostgreSQL connection budget, so the pool
  sizes must be tuned together.
- Splitting into services later would need explicit API boundaries. The
  services layer is where those boundaries would start.

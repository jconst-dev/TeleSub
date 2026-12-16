# Architecture

TeleSub has three runtime parts: a Next.js web app, a Rails JSON API, and a
Solid Queue worker. All three share one PostgreSQL database.

```mermaid
flowchart LR
  browser[Browser] -->|HTTPS in production, same origin| web[Next.js web<br/>pages + /api proxy]
  web -->|HTTP, internal network| api[Rails API<br/>Puma]
  api --> db[(PostgreSQL 17<br/>app + Solid Queue + Solid Cache)]
  worker[Solid Queue worker<br/>bin/jobs] --> db
  worker -.->|optional SMTP| mail[Mail server / Mailpit]
```

## Components

| Part | Code | Responsibility |
|---|---|---|
| Web | `frontend/` (Next.js 16, React 19, MUI 7) | Portuguese UI for admins, attendants and customers. `src/app/api/[...path]/route.ts` proxies `/api/*` to the backend at runtime, so the browser stays on one origin. |
| API | `app/` (Rails 8.1, API mode) | Authentication, authorization (Pundit), validation, domain services, JSON contracts (`docs/openapi.yaml`), PDF and CSV documents. |
| Worker | `bin/jobs` (Solid Queue) | Hourly billing run, daily overdue scan and maintenance (`config/recurring.yml`), plus optional e-mail. |
| Database | PostgreSQL 17 | Holds all state. The final guards are CHECK constraints, exclusion constraints, unique indexes and immutability triggers. |

## Request flow

1. The browser calls `/api/v1/...` on the web origin. The proxy forwards the
   cookie, CSRF token, idempotency key and forwarding headers, and returns
   the response unchanged.
2. Rails middleware rejects oversized bodies, rate-limits per IP and resolves
   the server-side session from the encrypted cookie.
3. Controllers authorize with a Pundit policy (deny by default), then call a
   service in `app/services`.
4. Services open short transactions through `Transactional.run`. They lock
   rows in a fixed order (subscription, then invoice), re-check state after
   locking, and write audit events and notifications in the same transaction.
5. Serializers in `app/serializers/serialize.rb` emit the documented JSON.

## Layout of the backend

```
app/models         persistence rules, value objects (MoneyMath, BillingCalendar, Clock)
app/services       domain operations (Subscriptions::*, Billing, Payments::*, Invoices::*, Catalog::Admin, Pricing)
app/policies       role rules per resource
app/controllers    thin HTTP layer + concerns (errors, auth, pagination, idempotency)
app/queries        reporting SQL (AnalyticsQuery)
app/documents      PDF (Prawn) and CSV exports
app/jobs           scheduled and background work
db/migrate         schema history, including the legacy data migration
lib/               middleware, rake tasks, demo and synthetic data
```

## Concurrency model

- Row locks serialize every change to one contract or invoice. Unique
  indexes back them up: one invoice per cycle, one successful payment per
  invoice, one pending payment per invoice, and one scheduled change per
  contract.
- Catalog rows are read with `FOR SHARE` while a contract is created, so a
  concurrent archive or price publish waits rather than producing an
  inconsistent snapshot.
- `Transactional.run` retries deadlocks, serialization failures and lock
  timeouts up to three times, and only at the outermost transaction.
- Retried HTTP requests are made safe by idempotency keys (see
  [api.md](api.md#idempotency)). The stored response and the effect commit in
  the same transaction.

See [domain.md](domain.md) for the money and calendar rules, and
[adr/](adr/) for the main decisions.

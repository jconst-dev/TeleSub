# TeleSub

*[Leia em português](README.pt-BR.md)*

TeleSub is a demonstration platform for managing a pay-TV subscription
business. It covers customers, a versioned catalog of plans, packs and
add-on services, contracts, monthly billing, invoices, simulated payments,
discounts, notifications, audit and reports. It has a Rails API, a Next.js
interface, and PostgreSQL as the only stateful dependency.

> **Not for real billing.** Payments are simulated, and the generated PDFs are
> demonstration invoices with no barcode, bank data or fiscal value.

## Origin

TeleSub started as a technical hiring challenge (a Rails API,
`tv_subscription`, and a Next.js front end, `tv-por-assinatura`). This
repository continues that work independently as version 1.0.0. It is **not**
the version delivered in the hiring process and contains no code, data or
credentials from any employer. The original commits are preserved in this
repository's history. The front end was imported from the original
repository's archive into `frontend/`.

## Features

- **Roles:** admin, attendant and customer, with a server-side policy on
  every action. Customers see only their own contracts, invoices and
  notifications.
- **Catalog:** plans, packs and add-on services. Prices are versioned with
  a validity date, pack composition is versioned, and items in use are
  archived instead of deleted.
- **Contracts:** exactly one plan or pack, plus distinct add-ons. Add-ons
  already included in the pack are never charged twice. Price snapshots are
  taken at signing. Plan changes apply at the next cycle or, by staff,
  immediately with proration; suspension, reactivation and cancellation are
  supported.
- **Billing:** monthly anchor calendar, billed in advance, daily proration,
  discounts (percentage or fixed, valid for a date range), immutable invoices, and
  an overdue scan.
- **Payments:** a simulated provider with idempotency keys. Double charges
  are blocked by database constraints.
- **Background jobs:** billing every hour (an interrupted run is completed
  by the next one), overdue scan at 02:00 and maintenance at 03:30 (Solid
  Queue), with a failed-jobs screen and operational metrics.
- **Reports:** MRR, amounts received, churn, delinquency, invoices by
  status, top plans and packs, and customer base evolution. Invoice PDFs.
- **Audit:** an append-only log of every sensitive action.
- **Security:** server-side sessions, CSRF tokens, per-request nonce CSP,
  rate limits that cannot be dodged with forged `X-Forwarded-For`, and
  role checks on every endpoint. See [security](docs/security.md).
- **Accessibility:** WCAG 2.1 A/AA checked with axe on every page, keyboard
  navigation and labeled forms. See [accessibility](docs/accessibility.md).
- **Legacy migration:** an in-place migration from the challenge schema,
  with preflight checks and a reconciliation report.

## Screenshots

| Dashboard | New contract | Invoice |
|---|---|---|
| ![Dashboard](docs/screenshots/dashboard.png) | ![New contract](docs/screenshots/new-subscription.png) | ![Invoice](docs/screenshots/invoice.png) |
| **Subscriptions** | **Reports** | **Mobile** |
| ![Subscriptions](docs/screenshots/subscriptions.png) | ![Reports](docs/screenshots/reports.png) | ![Mobile](docs/screenshots/mobile-dashboard.png) |

## Architecture

```mermaid
flowchart LR
  B[Browser] -->|HTTPS via your proxy| W[web: Next.js 16<br/>UI + /api proxy]
  W -->|HTTP, internal network| A[backend: Rails 8.1 API<br/>Pundit, services]
  J[worker: Solid Queue<br/>billing, overdue, maintenance] --> D
  A --> D[(PostgreSQL 17<br/>data, queue, cache)]
  M[migrate: one-shot db:prepare] --> D
```

| Layer | Stack |
|---|---|
| API | Ruby 3.4.13, Rails 8.1 (api_only), Pundit, Prawn, Solid Queue, Solid Cache |
| Database | PostgreSQL 17, `db/structure.sql` with constraints and triggers |
| UI | Next.js 16, React 19, MUI 7, TypeScript, types generated from OpenAPI |
| Tests | Minitest + SimpleCov, Vitest, Playwright, k6 |

More: [architecture](docs/architecture.md) · [domain and billing
calendar](docs/domain.md) · [API](docs/api.md) ([OpenAPI](docs/openapi.yaml))
· [ADRs](docs/adr).

## Quick start (Docker Compose)

Requirements: Git, Docker Engine 24+ with Compose v2, and OpenSSL (to
generate secrets).

```sh
git clone <repository-url> telesub && cd telesub
cp .env.example .env
# Replace the CHANGE_ME values, for example:
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 24)/" .env
sed -i "s/^SECRET_KEY_BASE=.*/SECRET_KEY_BASE=$(openssl rand -hex 64)/" .env

scripts/start.sh                     # builds the images and waits until every service is healthy
docker compose run --rm backend ./bin/rails telesub:create_admin
```

The command prompts for the e-mail, name and password (12 or more
characters). To script it, pass `-e ADMIN_EMAIL=… -e ADMIN_NAME=… -e
ADMIN_PASSWORD=…` to `docker compose run` instead. Open
<http://localhost:3000> and sign in with that account. No default password
exists.

Optional fictitious demo data: customers, contracts and invoices, plus the
accounts `admin@telesub.example.test`, `atendimento@telesub.example.test`
and `cliente@telesub.example.test`, all using `DEMO_PASSWORD`:

```sh
docker compose run --rm -e ALLOW_DEMO_SEED=1 -e DEMO_PASSWORD='choose-a-password' \
  backend ./bin/rails telesub:demo_seed
```

| URL | What |
|---|---|
| <http://localhost:3000> | Web application |
| <http://localhost:3000/api/v1/health/ready> | Readiness (database + migrations) |
| <http://localhost:8025> | Mailpit, only with `docker compose --profile mail up -d` and `SMTP_ADDRESS=mailpit` |

To stop the stack, run `scripts/stop.sh`. The data stays in the `pgdata`
volume.

## Running without Docker

You need Ruby 3.4.13, PostgreSQL 17 and Node.js 22. See
[docs/development.md](docs/development.md):

```sh
bundle install && bin/rails db:prepare && bin/rails telesub:create_admin
bin/rails server            # API on :5000
bin/jobs                    # worker
cd frontend && npm ci && BACKEND_URL=http://localhost:5000 npm run dev   # UI on :3000
```

## Tests

```sh
bin/rails test                       # backend (COVERAGE=1 for SimpleCov)
bin/rubocop && bin/brakeman -q && bundle exec bundle-audit check --update
cd frontend && npm run lint && npm run typecheck && npm run test:coverage && npm run check:api && npm run build
E2E_BASE_URL=http://localhost:3000 E2E_PASSWORD=<demo password> npm run test:e2e   # includes CSP and axe checks
```

Coverage floors: 90% of the backend's `app/` branches and 80% of the whole
frontend (`src/`, pages included). CI (`.github/workflows/ci.yml`) runs the
backend, frontend and end-to-end jobs, the security audits and a check of
the legacy migration.

## Operations

- **Backup and restore:** `scripts/backup.sh`, `scripts/verify-restore.sh
  <file>` and `scripts/restore.sh <file> <database>`.
- **HTTPS, configuration, logs, monitoring and upgrades:** see
  [docs/operations.md](docs/operations.md).
- **Security model and privacy:** see [docs/security.md](docs/security.md).
- **Performance method and measured results:** see
  [docs/performance.md](docs/performance.md).
- **Migrating a database from the original challenge:** see
  [docs/migration.md](docs/migration.md).

## Troubleshooting

| Problem | Fix |
|---|---|
| `scripts/start.sh` fails on `migrate` | `docker compose logs migrate`; check `.env` |
| The page loads but the API returns 403 | Add your host name to `APP_HOSTS` |
| The session is lost right after login | `SESSION_COOKIE_SECURE=true` requires HTTPS |
| Port 3000 is in use | Set `WEB_PORT` in `.env` |

## Limitations

- Payments are simulated. There are no fiscal invoices and no banking
  integration.
- The interface is Brazilian Portuguese only, and the currency is BRL only.
- TLS must be provided by a reverse proxy.
- One API host. Measured capacity and the recommended sizing are in
  [performance](docs/performance.md); there is no horizontal scaling setup.
- No MFA and no password reset by e-mail; accounts are created by an admin.
- The CSP allows inline style *attributes* only (see
  [security](docs/security.md#known-limitations)).
- See the [roadmap](docs/roadmap.md) for what is not included.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report vulnerabilities privately as
described in [SECURITY.md](SECURITY.md).

## Authorship and license

Original author: **itsuki-ALMA**. See the Git history and
[CHANGELOG.md](CHANGELOG.md).

**License: not defined.** The original README mentioned MIT, but no license
file was ever added. Because the project began as a hiring challenge, the
license is pending the owner's decision. Until then, no license is granted.
Third-party components keep their own licenses: see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

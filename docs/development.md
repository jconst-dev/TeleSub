# Development

## Requirements

- Ruby 3.4.13 (`.ruby-version`) and Bundler
- PostgreSQL 17 client and server (`pg_dump` 17 is needed for `db/structure.sql`)
- Node.js 22 and npm
- Optional: Docker, to run everything in containers (see [operations.md](operations.md))

## Backend

```sh
bundle install
export DB_HOST=localhost DB_USERNAME=telesub DB_PASSWORD=your-local-password
bin/rails db:prepare                     # creates the dev and test databases from db/structure.sql
bin/rails telesub:create_admin           # prompts for e-mail and password (12+ characters)
DEMO_PASSWORD=choose-a-password bin/rails telesub:demo_seed   # optional fictitious data
bin/rails server                         # http://localhost:5000
bin/jobs                                 # worker (billing, overdue scan, maintenance)
```

Database settings come from the environment (`DB_HOST`, `DB_PORT`,
`DB_USERNAME`, `DB_PASSWORD`, `DB_NAME`, `DB_NAME_TEST`); see
`config/database.yml`.

The schema lives in `db/structure.sql`, which holds triggers and exclusion
constraints that `schema.rb` cannot express. After changing a migration that
has not been released yet, regenerate the file from scratch: delete it, then
run `bin/rails db:drop db:create db:migrate`. On an empty database,
`db:migrate` loads the existing `structure.sql` instead of running the
migrations.

## Frontend

```sh
cd frontend
npm ci
BACKEND_URL=http://localhost:5000 npm run dev    # http://localhost:3000
```

The browser only talks to the Next.js origin. `/api/*` is proxied to
`BACKEND_URL` at runtime.

## Tests and checks

| Command | What it runs |
|---|---|
| `bin/rails test` | Minitest: models, services, DB constraints, API integration, jobs, concurrency (set `DB_POOL=12`) |
| `COVERAGE=1 bin/rails test` | Same, with a SimpleCov line + branch report in `coverage/` |
| `bin/rubocop` | Ruby style (rubocop-rails-omakase) |
| `bin/brakeman -q` | Static security analysis (2 documented ignores in `config/brakeman.ignore`) |
| `bundle exec bundle-audit check --update` | Known-vulnerable gems |
| `bin/rails telesub:verify_legacy_migration` | Migrates a sample legacy database and checks the result |
| `npm run lint` / `npm run typecheck` | ESLint, TypeScript |
| `npm test` | Vitest unit tests (`tests/unit`), pages included |
| `npm run test:coverage` | Same, with coverage over `src/`; fails below 80% |
| `npm run check:api` | Generated API types match `docs/openapi.yaml` |
| `npm run build` | Production build |
| `npm run test:e2e` | Playwright against a running stack (see below) |

### End-to-end tests

Playwright runs against a running stack that has the demo data loaded:

```sh
docker compose up -d --wait
docker compose run --rm -e ALLOW_DEMO_SEED=1 -e DEMO_PASSWORD=e2e-password-123 backend ./bin/rails telesub:demo_seed
cd frontend && E2E_BASE_URL=http://localhost:3000 E2E_PASSWORD=e2e-password-123 npm run test:e2e
```

The suites cover authentication, role access, the contract-to-payment flow,
catalog versioning, the administration pages, and layout on desktop, tablet
and mobile viewports.

## Conventions

- Money is always integer cents. Use `MoneyMath`, never floats.
- Dates come from `Clock.today` / `Clock.now` (the application time zone),
  never from `Date.today`.
- Every domain operation is a service in `app/services`. It locks the rows it
  changes and re-checks state after locking.
- New endpoints need a Pundit policy rule, an OpenAPI entry (the contract test
  fails otherwise), and a stable error `code`.
- UI text is Portuguese (pt-BR). Code, comments and docs are English.

# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased] - 1.0.0

The first release as TeleSub. It continues the original hiring-challenge
code (Rails API + Next.js front end) independently. See
[docs/migration.md](docs/migration.md) for the upgrade path and behavior
changes.

### Added

- Access accounts with admin, attendant and customer roles. Server-side
  sessions, CSRF protection, sign-in throttling and Pundit policies.
- Versioned catalog: prices valid by date, pack composition versions,
  archiving.
- Subscription lifecycle: price snapshots, activation, scheduled plan
  changes, suspension, cancellation and proration.
- Monthly billing on an anchor calendar, immutable invoices, discounts,
  simulated payments with idempotency keys, overdue scan and in-app
  notifications (optional e-mail).
- Reports (MRR, churn, delinquency, received amounts), an audit log and
  operational metrics.
- Solid Queue worker with recurring billing, overdue and maintenance jobs.
- Versioned JSON API `/api/v1` with stable error codes, pagination, request
  ids and an OpenAPI contract.
- New responsive Next.js interface (MUI 7) with role-based navigation.
- Docker Compose deployment, backup, restore and restore-verification
  scripts, and health checks.
- Test suites: Minitest (models, services, constraints, concurrency,
  integration, legacy regression), Vitest, Playwright (desktop, tablet,
  mobile), and the k6 load scenarios with the synthetic dataset tooling.
- English and Portuguese documentation.
- Per-request nonce Content-Security-Policy on every page.
- `TRUSTED_PROXY_HOPS` and `TRUSTED_PROXIES`: the client address used for
  rate limits and session records can no longer be forged with
  `X-Forwarded-For`.
- Automated accessibility checks (axe, WCAG 2.1 A/AA) on every page, and
  page-level unit tests; the frontend coverage floor (80%) now covers all of
  `src/`.
- `WEB_CONCURRENCY` sizing guidance from measured benchmarks
  ([docs/performance.md](docs/performance.md)).

### Changed

- Ruby 3.4.13, Rails 8.1, PostgreSQL 17, Next.js 16, React 19, MUI 7.
- Money is stored as integer cents. The schema moved to `db/structure.sql`.
- The billing run is scheduled every hour and is limited to one run at a
  time; an interrupted run is completed by the next one (ADR 0005). The
  billing-run endpoint enqueues the job and returns 202.
- Compose image tags are prefixed with `COMPOSE_PROJECT_NAME`, so stacks
  never share images.
- The legacy `users`/`signatures` data are migrated in place to
  `customers`/`subscriptions`, with preflight checks and a reconciliation
  report.

### Fixed

- Pack-only contracts no longer fail.
- Repeated add-ons are charged once, and unknown add-ons are rejected.
- Contract totals no longer change when the catalog changes.
- Deleting a referenced catalog item returns 409 instead of 500, and
  deleting an unused pack no longer fails with 409.
- An immediate plan change discards a scheduled plan change that would undo
  it; reactivation handles a change or cancellation that fell due during the
  suspension.
- Cancelling a suspended contract whose period already ended takes effect
  today instead of on a past date.
- A customer can no longer discard a change scheduled by staff.
- Voiding the final invoice of a canceled contract no longer leaves its
  adjustments pending forever.
- A stale idempotency record can be taken over by only one retry.
- Malformed JSON errors no longer echo the request body.
- Percent discounts reject values above 100% or with more than two decimals
  in the form.
- Color contrast of status chips and warning buttons meets WCAG AA.
- All endpoints were anonymous and CSRF was disabled; both are fixed.
- The front end had hard-coded `localhost` URLs and floating-point money
  math; both are fixed.

### Removed

- The "boleto/carnê" PDFs with barcodes. They are replaced by demonstration
  invoices with no banking data.
- Unused Rails scaffolding: importmap, Turbo, Stimulus, Action Cable, Kamal
  and Thruster.

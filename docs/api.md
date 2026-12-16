# API

The full contract is [`openapi.yaml`](openapi.yaml) (OpenAPI 3.1). A test
(`test/integration/openapi_contract_test.rb`) checks that every route is
documented. The frontend types in `frontend/src/lib/api-schema.d.ts` are
generated from the spec, and `npm run check:api` fails when they drift.

Base path: `/api/v1`. All bodies are JSON, except PDF and CSV downloads.

## Authentication and CSRF

1. `GET /auth/csrf` returns `{ csrf_token }` and starts a cookie session.
2. `POST /auth/login` with `{ email, password }` and the header
   `X-CSRF-Token` returns `{ user, csrf_token }`. The session rotates, so use
   the new token from then on.
3. Every non-GET request needs `X-CSRF-Token`.
4. `DELETE /auth/session` logs out. `GET /auth/sessions` and
   `DELETE /auth/sessions/:id` list and revoke your own sessions.

Sessions live on the server and the cookie holds only a token whose digest is
stored. Sessions expire after 2 h idle or 12 h in total, and are revoked on
logout, password change, or role/status change.

Login throttling: 5 failures per e-mail or 50 per IP within 15 minutes. The
API as a whole is limited to `API_RATE_LIMIT_PER_MINUTE` per IP (default
600).

## Roles

| Area | admin | attendant | customer |
|---|---|---|---|
| Customers | full | full | own record only |
| Catalog | full | read (incl. archived) | read active |
| Discounts | create / archive | read | — |
| Contracts | full | full | own: read, schedule change, schedule cancel |
| Invoices | read, pay (simulated), void, run billing | read, pay | own: read, PDF, pay |
| Payments | read, resolve | read, resolve | own: read |
| Reports | yes | yes | — |
| Accounts, audit, settings, jobs | yes | — | — |
| Notifications | — | — | own |

## Errors

```json
{ "error": { "code": "invoice_paid", "message": "Invoice is already paid.", "details": {}, "request_id": "…" } }
```

`code` is stable. The web app maps it to Portuguese text
(`frontend/src/lib/messages.ts`). Validation errors return
`validation_failed` with `details.fields`, already localized in pt-BR.
Database integrity violations return `422 constraint_violation`, timeouts
return `503 timeout`, and unexpected errors return
`500 internal_error`. Internal details are never included.

## Idempotency

`POST` operations with financial or contractual effect require an
`Idempotency-Key` header (8–128 characters of `[A-Za-z0-9_:-]`; without it
they return `400 idempotency_key_required`): contract create, activate,
change, cancel and reactivate, invoice payment, billing run, and payment
resolution. A key is scoped to the
user and the operation, and bound to a SHA-256 hash of the request:

| Situation | Result |
|---|---|
| Same key, same payload | The stored response is replayed and nothing runs twice |
| Same key, different payload | `409 idempotency_key_reused` |
| Same key while the first request still runs | `409 idempotency_in_progress` |
| The first attempt failed | The key is released, so a retry runs again |

Keys are kept for 24 hours.

## Pagination

List endpoints accept `page` and `per_page` (max 100) and return
`{ data: [...], meta: { page, per_page, total, total_pages } }`.

## Health and operations

- `GET /up` and `GET /api/v1/health/live`: the process answers.
- `GET /api/v1/health/ready`: the database is reachable and no migration
  is pending.
- `GET /api/v1/admin/metrics` (admin): worker heartbeat, queue sizes, and
  the last billing run.
- `POST /api/v1/invoices/billing_runs` (admin, `Idempotency-Key`): enqueues
  a billing run and returns `202 { status: "enqueued", job_id }`. The run
  itself happens in the worker; its result is the `billing.run` audit event.
  The scheduler also runs it every hour.

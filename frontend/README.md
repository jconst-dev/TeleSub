# TeleSub web

This is the Next.js 16 interface of TeleSub, in Brazilian Portuguese. See the
[repository README](../README.md) for setup, and
[docs/development.md](../docs/development.md) for the full workflow.

```sh
npm ci
BACKEND_URL=http://localhost:5000 npm run dev
```

| Path | Contents |
|---|---|
| `src/app/(app)/` | Authenticated pages; the navigation and allowed roles are in `src/components/nav.ts` |
| `src/app/api/[...path]/route.ts` | Runtime proxy to the Rails API (reads `BACKEND_URL` on every request) |
| `src/lib/api.ts` | Fetch client: CSRF, idempotency keys, timeouts, typed errors |
| `src/lib/api-schema.d.ts` | Generated from `../docs/openapi.yaml` (`npm run gen:api`; `npm run check:api` fails on drift) |
| `src/lib/messages.ts` | pt-BR messages for API error codes |
| `tests/unit`, `tests/e2e` | Vitest and Playwright |

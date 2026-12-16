# Security and privacy

TeleSub is a demonstration platform. It does not process real payments and
does not issue valid bank or fiscal documents. This page describes the
controls that exist and the known limits. To report a vulnerability, see
[SECURITY.md](../SECURITY.md).

## Controls

| Area | Implementation |
|---|---|
| Authentication | E-mail + password (bcrypt, 12–72 characters). Server-side sessions: a random token sits in an encrypted HttpOnly, SameSite=Lax cookie, and the database stores only its SHA-256 digest. Sessions expire after 2 h idle or 12 h in total and are revoked on logout or password change |
| Brute force | 5 failed sign-ins per e-mail and 50 per IP in 15 minutes. Error messages are generic, so they do not reveal whether an account exists |
| Authorization | Pundit policy on every action (admin, attendant, customer). Customers only see their own records; `test/integration/authorization_test.rb` covers the role matrix |
| CSRF | A per-session token is required on every state-changing request (`X-CSRF-Token`) |
| CORS | No cross-origin access: the browser calls the Next.js origin, which proxies to the API |
| Input | Strong parameters, model validations and database constraints (CHECK, FK, exclusion, immutability triggers). Request bodies are capped at 256 KiB (`MAX_REQUEST_BYTES`), chunked ones included |
| Idempotency | Payments, contract creation and changes, and the billing run require an `Idempotency-Key`. A retried request replays the first response; reusing a key with a different body returns 409 |
| Headers | Per-request nonce CSP on pages (`script-src 'self' 'nonce-…' 'strict-dynamic'`, `style-src 'self' 'nonce-…'`, `frame-ancestors 'none'`), `default-src 'none'` on API responses, `X-Frame-Options: DENY`, `nosniff`, a strict Referrer-Policy and a Permissions-Policy |
| Rate limiting | `API_RATE_LIMIT_PER_MINUTE` per IP (default 600). The client IP comes from the TCP peer unless trusted proxies are configured: the web server rewrites `X-Forwarded-For` from `TRUSTED_PROXY_HOPS` (`client-ip.cjs`), and the API drops forwarding headers from peers outside `TRUSTED_PROXIES` (`UntrustedForwardingHeaders` middleware) |
| Audit | Append-only `audit_events` (a trigger blocks UPDATE and DELETE) for sign-in, catalog, contract, billing, payment and account actions |
| Containers | Non-root, read-only root filesystem, `no-new-privileges`; only the web port is published, on 127.0.0.1 by default |
| Supply chain | Locked dependencies, CI actions pinned by commit SHA, Dependabot, `bundle-audit`, `npm audit`, Brakeman |

## Privacy

- Personal data stored: customer name, e-mail, and age or birth date.
  Account names and e-mails. Session IP and user
  agent.
- Logs filter passwords, tokens, e-mails, names and birth dates.
- Demo and load-test data are fictitious (`*.example.test` domains).
- Retention: sessions are deleted 7 days after they end, and idempotency
  records after 24 h. Contracts, invoices and payments are kept as financial
  history. Customers with history are anonymizable rather than deletable;
  this is a pending feature, see [roadmap.md](roadmap.md).
- Backups contain personal data. Encrypt and restrict them.

## Known limitations

- The CSP keeps one exception: `style-src-attr 'unsafe-inline'`. React and
  MUI set inline `style` attributes, which cannot carry a nonce. Style
  attributes cannot run script. Inline `<script>` and `<style>` elements
  without the nonce are blocked (`tests/e2e/security.spec.ts` checks every
  page for violations).
- The nonce makes every page dynamic: Next.js cannot serve them from its
  static cache. The pages are client-rendered shells, so the cost is small.
- Behind more than one proxy, `TRUSTED_PROXY_HOPS` must match the real
  number of proxies. Too high a value lets a client choose its own address;
  too low a value makes every client share the proxy's address.
- The API does not terminate TLS. HTTPS requires a reverse proxy (see
  [operations.md](operations.md)).
- There is no MFA, password-reset e-mail or account self-registration.
  Accounts are created by an admin.
- The throttling counters live in the Solid Cache database table. They work
  across processes but add a write per failed sign-in.

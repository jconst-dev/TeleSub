# Roadmap

These items are outside v1.0.0. None of them is committed to a date.

- Customer anonymization that keeps financial history (LGPD-style requests)
- Password reset by e-mail, and optional TOTP MFA for staff
- A payment-provider sandbox integration behind the existing `Payment` model.
  Real billing would need a provider contract, fiscal invoices (NFS-e) and a
  compliance review
- Charts over longer periods (reports already export CSV and PDF)
- English UI (the messages are already centralized in `frontend/src/lib/messages.ts`)
- Dependency major upgrades deferred from 1.0.0: MUI 9, TypeScript 7, ESLint 10, jsdom 31
- Screen reader testing (NVDA, VoiceOver) and tagged (accessible) PDF invoices
- Observability exporters (OpenTelemetry / Prometheus) in addition to `/admin/metrics`
- Partitioning `invoices` and `audit_events` by month beyond tens of millions of rows

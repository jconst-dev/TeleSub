# ADR 0002: Integer cents, versioned prices, monthly anchor billing

- Status: accepted
- Date: 2026-12

## Context

v0 stored decimal prices on catalog rows and recalculated totals from the
current catalog. A price change therefore rewrote every existing contract.

## Decision

- Money is an integer number of BRL cents. Each line is rounded half-up once.
- Prices are `price_versions` with a validity date and can only be published
  for future dates. Contracts snapshot the price of each item at signing.
- Billing is monthly and paid in advance. Each contract has an anchor day
  (days 29–31 fall back to the last day of shorter months). Mid-cycle changes
  are prorated by day and charged or credited on the next invoice.
- Issued invoices are immutable (enforced by a trigger). Corrections are new
  documents.

## Consequences

Totals are reproducible and auditable. Price increases never affect existing
contracts. The trade-off is more tables and an explicit migration of legacy
prices (see [migration.md](../migration.md)).

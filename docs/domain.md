# Domain and financial calendar

All monetary values are **integer cents in BRL**. Each line is rounded
half-up once, and floating point is never used. The UI formats values with
`Intl.NumberFormat("pt-BR")` but never calculates them: totals always come
from the API.

## Catalog

- **Plans** and **packs** are base products. A contract has exactly one of
  them (plan XOR pack), enforced by a CHECK constraint.
- **Additional services** are channels or add-ons. A contract can list each
  one only once.
- A pack has **compositions**: versioned lists of services with validity
  dates. An extra already included in the pack is reported as redundant by
  the quote and is never charged twice.
- Prices are **price versions** with `[starts_on, ends_on)` validity.
  Versions of one item never overlap (exclusion constraint), and versions
  already in effect are immutable (trigger). A new price may start today or
  later, never in the past.
- Items used by contracts or packs can only be **archived**. An item that
  was never contracted nor included in a pack can be deleted.

## Contract lifecycle

```mermaid
stateDiagram-v2
  [*] --> pending: create (activate=false) / legacy migration
  [*] --> active: create (activate=true)
  pending --> active: activate
  pending --> canceled: cancel
  active --> suspended: suspend (staff) / auto-suspend
  suspended --> active: reactivate (no overdue invoices)
  active --> canceled: cancel now (staff) / scheduled cancel at period end
  suspended --> canceled: cancel (staff) / scheduled cancel date reached
```

- On creation, the contract **snapshots** its items with their current
  prices (`subscription_items`). Later catalog changes do not affect it.
- A **change** applies either immediately (staff only, prorated) or at the
  next cycle (staff or the customer). Only one change can be scheduled at a
  time. Staff can discard any scheduled change; a customer can discard only
  one the customer scheduled. An immediate change discards a scheduled plan
  change (it would undo the new items), but keeps a scheduled cancellation.
- **Cancelling a suspended contract** at period end takes effect today when
  the paid period is already over, instead of on a past date.
- **Reactivation** requires no overdue invoices. A plan change that fell due
  while the contract was suspended is discarded (recorded in the history);
  a cancellation that fell due blocks reactivation (`409
  cancellation_due`), because the contract should already have ended.
- **Cancellation** is never destructive: the history, items and invoices are
  kept.

## Billing calendar

- Cycles are monthly from the **anchor date** (the activation day). Cycle
  `n` runs from `anchor >> n` to `anchor >> (n+1)`. Ruby's `Date#>>` clamps
  to the last day of shorter months while keeping the anchor, so an anchor of
  Jan 31 gives Feb 28 (or Feb 29), then Mar 31.
- Invoices are issued **in advance** at the start of each cycle and are due
  after `invoice_due_days` (default 5).
- The billing job runs every hour and catches up missed cycles, up to
  `billing_catch_up_limit` per run (default 3). The unique index on
  `(subscription_id, period_start)` makes reruns harmless.
- **Overdue** is derived, not stored: an `open` invoice whose `due_on` is
  before today. Stored statuses are `draft`, `open`, `paid` and `void`.
  Issued invoices and their lines are immutable (triggers).
- Suspended contracts do not renew. When `auto_suspend_enabled` is on,
  contracts whose oldest overdue invoice is older than
  `suspension_grace_days` are suspended. No fines or interest are charged.

## Proration

Immediate changes credit the removed items and charge the added items for the
remaining days of the current cycle:

```
amount = round_half_up(unit_price × remaining_days / cycle_days)   (per line)
```

Example: R$ 100 → R$ 160 with 15 of 30 days left gives −50.00 + 80.00 =
+30.00. Adjustments are billed on the **next** invoice. A credit larger than
that invoice carries over to the following one.

Proration uses the catalog prices of the items and ignores the contract's
discount: a discount applies to invoices, not to adjustments. A customer with
a 10% discount who upgrades mid-cycle pays the full prorated difference once,
and the discounted price from the next invoice on. This keeps the adjustment
independent of discount windows that may start or end inside the cycle. On a final invoice, an
unused credit is forfeited (there is no real money to refund). A zero-total
invoice is marked paid automatically.

**Voiding** an invoice of an active or suspended contract releases its
adjustments, so the next invoice bills them again. On a canceled contract
there is no next invoice: the adjustments stay with the void invoice and are
written off (recorded in the audit event).

## Discounts

Discounts are percentage (basis points) or fixed (cents), applied to the
whole subscription or to one plan, pack or service, with a half-open
validity window. A discount never exceeds the eligible amount. Its value and
scope cannot change after creation. Archiving one stops it on future
invoices.

## Payments (simulation)

Payments are **simulated**. The operator chooses the outcome (approved,
declined or pending), and no card, bank or PIX data is ever requested. Only
full payment of an open invoice is accepted. A pending payment is later
resolved by staff. Invoices, PDFs and payments are clearly labeled as
demonstration documents with no fiscal or banking value.

## Reports

`AnalyticsQuery#summary` reads persisted data only:

| Indicator | Formula |
|---|---|
| MRR | For each contract active on the reference date (activated, not canceled, not suspended), the items valid on that date minus the discount valid on that date |
| Active contracts | Count of those contracts |
| Average ticket | MRR ÷ active contracts (half-up) |
| Received (simulated) | Sum of successful simulated payments processed in the period |
| Churn | Contracts canceled in the period among those active at its start, in basis points |
| Delinquency | Count and total of overdue invoices on the reference date |
| Base evolution | Active contracts at the end of each of the last 6 months |

# Migrating from the original challenge (v0) to v1

The original API stored customers in `users`, contracts in `signatures`,
prices as decimals on catalog rows, and recalculated totals from the current
catalog. Migrations `20261215000001`–`09` convert that schema in place, keep
IDs, and never delete or silently alter business data.

## What happens

| v0 | v1 |
|---|---|
| `users` (customers) | `customers`, with normalized e-mail, the legacy age kept, `birth_date` optional, and a CHECK for 18+ |
| — | `users` recreated as access accounts (admin, attendant, customer) + `sessions` |
| `price` on plans, packs and services | `price_versions` in integer cents (half-up), valid from the migration date |
| `pack_services` | versioned `pack_versions` + `pack_version_services` |
| `signatures` | `subscriptions` with plan XOR pack and status **pending**; items snapshotted from the observable price and flagged `legacy_migration`; `legacy_total_cents` kept for reference |

Legacy contracts become `pending` because the original system never billed
anything, so no billing history is invented. An operator reviews each one and
activates it to start the monthly cycle.

## Preflight and reconciliation

Rows that cannot satisfy v1 rules abort the migration with a report, and
nothing is changed:

- Customers: missing name, e-mail or age; age under 18 or over 130; or the
  same e-mail after normalization.
- Catalog: missing name or price, a negative or oversized price, or the same
  name after normalization.

Fix those rows manually (for example, merge the duplicates or correct the
age) and run `bin/rails db:migrate` again.

Ambiguities that have a safe automatic answer are applied and recorded in
`migration_reconciliation_entries`, visible under **Configurações →
Conciliação**:

| Issue | Decision |
|---|---|
| `duplicate_pack_service_removed` | A service listed twice in a pack is kept once |
| `price_rounded_to_cents` | A decimal price is rounded half-up to cents |
| `duplicate_extra_service_collapsed` | An extra repeated in a contract is charged once |
| `extra_included_in_pack_dropped` | An extra already included in the contract's pack is not charged |
| `plan_and_pack_both_set_pack_kept` | A contract with both a plan and a pack keeps the pack, because the legacy total used the pack price first |
| `legacy_total_value_not_reproducible` | The stored legacy total differs from the migrated items. Both values are kept |

The legacy data migration is irreversible (`down` raises). **Back up before
migrating.**

## Verifying

`bin/rails telesub:verify_legacy_migration` loads the legacy schema and a
sample dataset (`test/fixtures/files/`) into a scratch database whose name
ends with `_legacy_check`, migrates it, and checks IDs, normalization,
XOR, items, rounding and the expected reconciliation entries.
`test/integration/legacy_regression_test.rb` maps each original behavior to
v1, either preserved or fixed.

## Behavior changes

| v0 | v1 |
|---|---|
| Endpoints were anonymous | Authentication, roles and CSRF are required |
| A pack-only contract crashed (NOT NULL) | It works |
| Repeated extras were charged twice | They are charged once |
| Unknown extras were silently ignored | They are rejected |
| The total was recalculated from the current catalog | The contracted price is kept |
| Deleting a referenced catalog item raised a 500 | The API returns 409 and asks you to archive the item instead |
| Deleting a contract destroyed it | Contracts are canceled and keep their history |
| The age rule (18+) | Preserved |
| An extra included in the pack is not charged | Preserved (and now reachable) |
| "Boleto/carnê" PDF with a barcode | Replaced by demonstration invoices with no barcode or banking data |

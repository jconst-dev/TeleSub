# ADR 0003: Row locks, retries and idempotency keys for financial writes

- Status: accepted
- Date: 2026-12

## Context

Double clicks, retried requests and concurrent billing runs could duplicate
invoices or payments.

## Decision

- Each financial operation runs in one transaction. It locks the rows it
  changes (`FOR UPDATE`) in a fixed order and re-checks state after locking.
- The billing sweep takes each contract lock with `SKIP LOCKED` first, so
  parallel runs split the work instead of queueing on the same rows. Skipped
  contracts get a final pass with a blocking lock.
- `Transactional` retries serialization failures and deadlocks a bounded
  number of times.
- Unique constraints are the last line of defense: one invoice per contract
  and period, and one successful payment per invoice.
- Clients send an `Idempotency-Key`. The first response is stored for 24 h and
  replayed, and a different body with the same key is rejected.

## Consequences

`test/concurrency` exercises parallel payments, billing runs and catalog
changes, and the database guarantees hold even if application code
regresses. Lock waits bound throughput on a single hot contract, which is
acceptable for this domain.

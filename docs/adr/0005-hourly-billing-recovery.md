# ADR 0005: Hourly billing run as the recovery mechanism

- Status: accepted
- Date: 2026-12

## Context

The billing run was scheduled once a day. When the worker died during a run
(a crash, `docker kill`, a host restart), Solid Queue does not resume the
job: after about five minutes without a heartbeat it prunes the dead process
and marks the job failed (`ProcessPrunedError`). The contracts the run had
not reached stayed unbilled until someone retried the job or until the next
day. Recovery had to stay within Solid Queue and PostgreSQL, with no new
service.

## Decision

- `config/recurring.yml` runs `BillingRunJob` every hour at minute 5. The job
  is idempotent (ADR 0003): a run with nothing due does a single indexed
  query and ends, and a run after an interruption bills only the contracts
  still due.
- `limits_concurrency to: 1, key: "billing_run", duration: 1.hour,
  on_conflict: :discard`: at most one run executes. A run enqueued while
  another is in progress (the hourly one and the button in the UI, for
  example) is discarded instead of queueing.
- `POST /invoices/billing_runs` only enqueues the job and returns 202. A long
  run no longer holds an HTTP request open.
- Every run writes a `billing.run` audit event with its counts, which the
  operations panel shows as the last billing run.

## Consequences

- An interrupted run is completed within about an hour, without an operator.
  A failed job is still listed under **Configurações** and can be retried
  sooner.
- Invoices are issued at most about an hour after a cycle starts, instead of
  at 01:00. Due dates are computed from the issue date, so nothing else
  changes for the customer.
- The audit log receives 24 `billing.run` events a day, most with zero
  invoices.
- If a run takes longer than the one-hour concurrency window, a second run
  may start. That is safe: the two split the contracts through
  `SKIP LOCKED`.

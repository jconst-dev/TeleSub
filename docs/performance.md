# Performance

Measured on 2026-12-15 against the production Docker Compose stack built from
a clean copy of the repository (the default configuration, untuned). These
are numbers from one developer machine, not a capacity guarantee.

## Environment

- AMD Ryzen 7 5700G (8 cores / 16 threads), 32 GB RAM, Docker Desktop 29.2
  on Windows (WSL2 backend). k6 2.4.0 runs in a container on the same machine
  and the same Docker network, so the load generator competes with the
  system for CPU.
- Stack defaults: 1 Puma process × 5 threads (`RAILS_MAX_THREADS=5`), a
  single Next.js process, PostgreSQL 17 with the default settings, and 1
  Solid Queue worker.
- `API_RATE_LIMIT_PER_MINUTE` was raised for the test, because all virtual
  users share one IP.

## Method

1. Create a fresh `telesub_load` database, then run `telesub:demo_seed` and
   `telesub:load:seed SIZE=…`. The synthetic data is fictitious
   (`*.load.example.test`); inserts are set-based and pass through every
   constraint and trigger.
2. Run `perf/k6/telesub.js` for 90 s per scenario through the web
   container (the browser path, Next.js proxy included):
   - **Staff virtual users** (3 of 4): search customers, list and open
     contracts, list invoices, quote, and occasionally the reports summary.
     Writes: create a customer, create a contract with an `Idempotency-Key`
     (then replay it once, expecting the same response), and pay the first
     invoice.
   - **Customer virtual users** (1 of 4): session, their own contracts,
     their own invoices, plans.
   - **realistic** mode adds 1–3 s of think time between steps; **saturated**
     mode removes it, so every virtual user fires back-to-back.
3. Sample `docker stats` and the PostgreSQL connection count every ~2 s.
4. After every scenario, run `telesub:load:reconcile` (no duplicate cycles
   or payments, paid ⇔ one successful payment of the exact amount, lines =
   totals). After each dataset, run an extra SQL audit: recurring lines equal
   the contract's price snapshot, each snapshot equals its historical price
   version, and that version was valid on the item's start date.

Targets (k6 thresholds): read p95 < 300 ms, write p95 < 500 ms, and zero
unexpected responses.

## Datasets

| Size | Customers | Contracts | Invoices | Payments | Seed time |
|---|---|---|---|---|---|
| small | 105 | 205 | 1,411 | 1,141 | 18 s |
| medium | 1,005 | 2,005 | 14,011 | 11,401 | 23 s |
| large | 10,005 | 20,005 | 140,011 | 114,001 | 75 s |
| stress | 50,005 | 100,005 | 700,011 | 570,001 | 244 s |

## API results

Latencies in ms, measured at the client. *Targets* = whether the k6
thresholds were met. Peak CPU is per container (100% = one core).

| Dataset | Mode | VUs | Read p50/p95/p99 ms | Write p50/p95/p99 ms | req/s | Errors | Targets | API CPU peak / RSS MiB | Web CPU peak | DB CPU peak / RSS MiB | DB conns peak | Reconcile |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| small | realistic | 10 | 15 / 46 / 200 | 35 / 86 / 176 | 5.1 | 0.00% | pass | 275% / 179 | 27% | 20% / 88 | 10 | ok |
| small | realistic | 25 | 15 / 27 / 508 | 35 / 62 / 78 | 11.7 | 0.00% | pass | 123% / 186 | 20% | 9% / 101 | 11 | ok |
| small | realistic | 50 | 14 / 26 / 937 | 29 / 61 / 69 | 23.9 | 0.00% | pass | 494% / 189 | 25% | 15% / 104 | 10 | ok |
| small | realistic | 100 | 15 / 44 / 2253 | 34 / 76 / 124 | 46.4 | 0.00% | pass | 433% / 242 | 36% | 27% / 111 | 11 | ok |
| small | saturated | 10 | 69 / 104 / 135 | 97 / 162 / 212 | 125.8 | 0.00% | pass | 228% / 186 | 62% | 46% / 100 | 11 | ok |
| small | saturated | 25 | 183 / 282 / 398 | 209 / 329 / 425 | 122.5 | 0.00% | pass | 447% / 188 | 66% | 45% / 102 | 11 | ok |
| small | saturated | 50 | 373 / 521 / 1143 | 411 / 581 / 1215 | 120.7 | 0.00% | FAIL | 136% / 251 | 59% | 42% / 109 | 11 | ok |
| small | saturated | 100 | 734 / 1126 / 3545 | 759 / 1057 / 3532 | 119.6 | 0.00% | FAIL | 439% / 193 | 65% | 52% / 140 | 12 | ok |
| medium | realistic | 10 | 24 / 77 / 426 | 51 / 178 / 326 | 5.0 | 0.00% | pass | 64% / 178 | 15% | 11% / 158 | 9 | ok |
| medium | realistic | 25 | 23 / 43 / 494 | 50 / 97 / 171 | 12.5 | 0.00% | pass | 458% / 185 | 25% | 19% / 206 | 11 | ok |
| medium | realistic | 50 | 24 / 59 / 1140 | 53 / 117 / 145 | 24.2 | 0.00% | pass | 78% / 188 | 43% | 27% / 210 | 11 | ok |
| medium | realistic | 100 | 32 / 131 / 2450 | 70 / 189 / 236 | 45.6 | 0.00% | pass | 424% / 190 | 57% | 37% / 217 | 12 | ok |
| medium | saturated | 10 | 116 / 179 / 222 | 161 / 263 / 326 | 74.4 | 0.00% | pass | 138% / 185 | 85% | 50% / 203 | 11 | ok |
| medium | saturated | 25 | 307 / 433 / 846 | 356 / 509 / 910 | 72.8 | 0.00% | FAIL | 400% / 187 | 70% | 49% / 208 | 11 | ok |
| medium | saturated | 50 | 602 / 845 / 3380 | 645 / 921 / 3424 | 76.7 | 0.00% | FAIL | 388% / 190 | 110% | 47% / 215 | 12 | ok |
| medium | saturated | 100 | 1346 / 2012 / 3981 | 1361 / 1948 / 74764 | 68.2 | 0.00% | FAIL | 444% / 216 | 58% | 53% / 221 | 12 | ok |
| large | realistic | 10 | 27 / 66 / 476 | 58 / 142 / 350 | 4.8 | 0.00% | pass | 90% / 208 | 18% | 40% / 298 | 11 | ok |
| large | realistic | 25 | 23 / 47 / 433 | 47 / 105 / 126 | 11.9 | 0.00% | pass | 454% / 187 | 42% | 58% / 454 | 11 | ok |
| large | realistic | 50 | 26 / 69 / 789 | 56 / 136 / 181 | 23.7 | 0.00% | pass | 470% / 188 | 31% | 76% / 462 | 12 | ok |
| large | realistic | 100 | 31 / 280 / 2228 | 64 / 219 / 428 | 44.4 | 0.00% | pass | 490% / 191 | 55% | 86% / 470 | 13 | ok |
| large | saturated | 10 | 113 / 177 / 457 | 155 / 266 / 339 | 76.7 | 0.00% | pass | 181% / 234 | 68% | 203% / 443 | 11 | ok |
| large | saturated | 25 | 296 / 432 / 943 | 340 / 487 / 581 | 77.0 | 0.00% | FAIL | 440% / 230 | 57% | 202% / 460 | 10 | ok |
| large | saturated | 50 | 628 / 909 / 1610 | 682 / 957 / 1696 | 73.0 | 0.00% | FAIL | 169% / 191 | 105% | 175% / 483 | 11 | ok |
| large | saturated | 100 | 756 / 1033 / 1964 | 782 / 1054 / 1954 | 121.3 | 0.00% | FAIL | 435% / 194 | 44% | 127% / 478 | 13 | ok |
| stress | realistic | 10 | 18 / 94 / 590 | 31 / 100 / 188 | 4.8 | 0.00% | pass | 82% / 250 | 18% | 109% / 955 | 10 | ok |
| stress | realistic | 25 | 17 / 76 / 571 | 28 / 55 / 117 | 12.3 | 0.00% | pass | 331% / 243 | 23% | 104% / 1094 | 11 | ok |
| stress | realistic | 50 | 18 / 87 / 1014 | 32 / 67 / 91 | 24.5 | 0.00% | pass | 406% / 187 | 29% | 102% / 1096 | 10 | ok |
| stress | realistic | 100 | 21 / 104 / 2546 | 38 / 83 / 121 | 47.4 | 0.00% | pass | 452% / 257 | 32% | 401% / 1116 | 12 | ok |
| stress | saturated | 10 | 73 / 144 / 632 | 100 / 161 / 193 | 109.7 | 0.00% | pass | 129% / 185 | 61% | 319% / 1070 | 13 | ok |
| stress | saturated | 25 | 194 / 310 / 855 | 210 / 319 / 417 | 112.9 | 0.00% | FAIL | 185% / 187 | 55% | 330% / 1110 | 12 | ok |
| stress | saturated | 50 | 478 / 756 / 3343 | 509 / 749 / 3395 | 89.7 | 0.00% | FAIL | 162% / 189 | 52% | 408% / 1109 | 10 | ok |
| stress | saturated | 100 | 910 / 1494 / 3845 | 937 / 1315 / 3890 | 99.2 | 0.00% | FAIL | 233% / 192 | 61% | 437% / 1128 | 12 | ok |

**Summary**

- **Correctness:** 32 of 32 scenarios finished with **0 HTTP errors**, and
  **the reconciliation passed after every scenario**. The extra SQL audit
  found 0 discrepancies on every dataset (also after the billing runs
  below, at 905,142 invoices).
- **With realistic think time,** every dataset (up to 100,000 contracts)
  met the targets at every load level (up to 100 virtual users). Read p95
  stays under 300 ms throughout.
- **With saturated load,** the targets are met at 10 virtual users (and at
  25 for the small dataset). Beyond that the p95 exceeds them.
  These are **not met** results.
  - Throughput tops out at about **70–125 req/s**.
  - Extra virtual users only queue: latency grows linearly while req/s
    stays flat.
  - The single default Puma process (5 threads) is the bottleneck. The API
    container peaks at about 4–5 cores (bcrypt sign-ins and GC run outside
    the Ruby GVL), while PostgreSQL holds about 10–13 connections.
- **The p99 in realistic mode** (up to about 2.5 s at 100 virtual users)
  comes from the start of each run. All virtual users sign in at the same
  moment, and bcrypt hashing queues the first requests. The p50 stays at
  15–35 ms.
- **Outlier:** in medium / saturated / 100 virtual users, a few requests
  took about 75 s at the client, while the slowest Rails request in that
  window took 320 ms. The delay happened before Rails. The likely cause is
  connection queueing in the single Node.js process and TCP retransmits
  under saturation. **This is a hypothesis, not a confirmed cause.**
- **Rate-limit counter:** under saturation, some requests waited on the
  Solid Cache row that holds the per-IP rate-limit counter. All the load
  comes from one IP here, which serializes on one row. Real traffic is
  spread over many IPs.

To scale beyond this, run more Puma processes (`WEB_CONCURRENCY`) or
containers, and more Next.js replicas behind the proxy. PostgreSQL was not
the limiting factor at these volumes. No tuning was applied for these
measurements.

## Billing

The billing sweep ran on the stress dataset, for a future date, using
`BillingRunJob.perform_now(date)` in separate processes.

| Run | Contracts due | Invoices issued | Failures | Time | Throughput |
|---|---|---|---|---|---|
| 2 concurrent runs, before the fix | 101,712 | 35,273 + 66,439 = 101,712 | 22 + 10 (statement timeout) | 1,326 s | ~77 invoices/s |
| 2 concurrent runs, with `SKIP LOCKED` | 78,363 | 39,122 + 39,241 = 78,363 | 0 | 749 s | ~105 invoices/s |
| Repeat run for the same date | 0 pending | 0 | 0 | 0.1 s | (idempotent) |

The first concurrent run exposed a real problem. Both runs walked the same
contracts in the same order, so one mostly waited on the other's row lock.
When a commit stalled on WAL fsync, the waiter hit the 15 s statement timeout
and reported a failure. No invoice was lost or duplicated, because the other
run billed those contracts.

The fix: the first pass takes the lock with `SKIP LOCKED`, and the skipped
contracts get a final blocking pass. Covered by
`test/concurrency/concurrency_test.rb` ("billing skips a contract locked
elsewhere…"), which fails without the fix. Each contract is billed in its own
transaction and commit, so on this machine throughput is bound by fsync.

## Recovery from a killed worker

The test queued `BillingRunJob` (stress dataset, 101,712 contracts due),
killed the worker container with `SIGKILL` mid-run, and started it again:

- 3,425 invoices had been committed before the kill. The job stayed claimed
  by the dead process.
- After about 5 minutes without a heartbeat, Solid Queue pruned the process
  and moved the job to the failed jobs (`ProcessPrunedError`). **It does not
  re-run the job automatically.**
- An admin retried it through the API (`POST /admin/failed_jobs/:id/retry`,
  the same action as **Configurações**). The retry processed the remaining
  contracts in about 23 minutes with one worker (~79 invoices/s), with 0
  failures.
- Afterwards, the reconciliation and the SQL audit reported 0
  discrepancies, including 0 duplicate cycles, across 1,017,966 invoices.

Partial failures inside a contract roll back that contract's transaction
only, and the run reports it in its `billing.run` audit event. This is
covered by `test/jobs/billing_run_job_test.rb` and
`test/services/transactional_test.rb`.

# Operations

## Running with Docker Compose

```sh
cp .env.example .env        # then replace every CHANGE_ME value
scripts/start.sh            # docker compose up -d --build
docker compose run --rm backend ./bin/rails telesub:create_admin
```

| Service | Purpose | Exposed |
|---|---|---|
| `db` | PostgreSQL 17, volume `pgdata` | no |
| `migrate` | one-shot `db:prepare` before the API and the worker start | no |
| `backend` | Rails API (Puma), healthcheck `/up` | internal only |
| `worker` | Solid Queue (`bin/jobs`): billing every hour at minute 5, overdue scan at 02:00, maintenance at 03:30 | no |
| `web` | Next.js, healthcheck `/healthz` | `127.0.0.1:3000` |
| `mailpit` | optional mail catcher (`--profile mail`) | `127.0.0.1:8025` |

Containers run as non-root users, with a read-only root filesystem and
`no-new-privileges`. Images contain no secrets: everything comes from
`.env`.

The optional demo dataset (`ALLOW_DEMO_SEED=1` is required in production):

```sh
docker compose run --rm -e ALLOW_DEMO_SEED=1 -e DEMO_PASSWORD=choose-one backend ./bin/rails telesub:demo_seed
```

## Running more than one stack

Each stack needs its own Compose project name and port. Without them, a
second checkout *recreates the first stack's containers*:

```sh
COMPOSE_PROJECT_NAME=telesub-staging WEB_PORT=3200 docker compose up -d --build
```

- The project name prefixes the containers, the volume (`<project>_pgdata`)
  and the network (`<project>_default`).
- Set `WEB_PORT` in that checkout's `.env`, and add the web container's host
  name to `APP_HOSTS` if you call it from inside the network.
- Image tags also come from the project name (`<project>-api:1.0.0`,
  `<project>-web:1.0.0`), so building one stack never replaces the images
  another stack runs.
- Put `COMPOSE_PROJECT_NAME` in each checkout's `.env` rather than on the
  command line, so that every later `docker compose` command in that
  directory targets the same project.

## Configuration

See `.env.example` for all variables. The important ones:

| Variable | Notes |
|---|---|
| `SECRET_KEY_BASE` | `openssl rand -hex 64`; rotating it ends every session |
| `POSTGRES_PASSWORD` | database password, internal network only |
| `APP_HOSTS` | host names allowed by Rails host authorization: the public domain, plus `localhost` locally |
| `ASSUME_SSL`, `FORCE_SSL`, `SESSION_COOKIE_SECURE` | set all three to `true` behind HTTPS |
| `API_RATE_LIMIT_PER_MINUTE` | per-IP API limit (default 600) |
| `TRUSTED_PROXY_HOPS` | number of reverse proxies in front of `web` that append to `X-Forwarded-For` (default 0, see below) |
| `TRUSTED_PROXIES` | networks whose forwarding headers the API accepts (default: loopback and private ranges, where `web` runs) |
| `WEB_CONCURRENCY`, `RAILS_MAX_THREADS` | Puma processes and threads per process of the API (see "Sizing") |
| `SMTP_ADDRESS`, `SMTP_PORT` | optional e-mail notifications |

## HTTPS and production notes

The stack does not terminate TLS. In production, put a reverse proxy with
certificates in front of `web` (Caddy, Nginx or Traefik, for example):

- Have the proxy append the client address to `X-Forwarded-For` and set
  `X-Forwarded-Proto`, and set `TRUSTED_PROXY_HOPS=1` (one proxy). The web
  server then takes the client address from that hop and discards anything
  the client wrote before it. With the default `0`, the address of the TCP
  peer is used and any `X-Forwarded-For` sent by the client is ignored, so
  rate limits and session records cannot be fooled by a forged header.
- The API, in turn, accepts forwarding headers only from `TRUSTED_PROXIES`
  (the `web` container's network by default) and strips them from any other
  peer.
- Set `ASSUME_SSL=true`, `FORCE_SSL=true` and `SESSION_COOKIE_SECURE=true`.
- Set `APP_HOSTS` to your domain.
- Keep `WEB_BIND=127.0.0.1` so that only the proxy reaches the app.

This project is a demonstration platform. It processes no real payments and
issues no fiscal documents. No hosting is provided or implied.

## Backups

```sh
scripts/backup.sh                         # ./backups/telesub-<UTC timestamp>.dump + .sha256
scripts/verify-restore.sh backups/<file>  # restore into a scratch DB, compare counts and totals
scripts/restore.sh backups/<file> <db>    # asks you to type the target name; for the live DB it
                                          # stops backend/worker/web, replaces the data and restarts them
```

Backups contain personal data (names, e-mails, ages). Store them encrypted,
limit access, and delete old ones according to your retention policy.

## Monitoring

- `GET /api/v1/health/ready`: the database is reachable and no migration
  is pending.
- `GET /api/v1/admin/metrics` (admin): worker heartbeat, ready, scheduled
  and failed jobs, the age of the oldest ready job, and the last billing
  run. The same data appears under **Configurações → Operação**.
- Failed jobs can be retried from **Configurações** or through
  `POST /api/v1/admin/failed_jobs/:id/retry`.
- Every billing run writes a `billing.run` audit event with its counts and
  failures.
- **If the worker dies mid-job** (a crash, `docker kill`, or a host reboot),
  Solid Queue does not resume the job. After about 5 minutes without a
  heartbeat, it prunes the dead process and moves the job to the failed jobs
  (`ProcessPrunedError`). Retry it under **Configurações**. Billing is
  idempotent: contracts already billed are skipped. You do not have to retry
  it: the scheduler starts a billing run every hour (minute 5), and that run
  bills the contracts the interrupted one did not reach, catching up missed
  cycles up to `billing_catch_up_limit`. Only one billing run executes at a
  time; one enqueued while another is running (for example the button in
  **Faturas** pressed during the hourly run) is discarded.

## Logs and retention

- Rails logs go to stdout and are tagged with the request id. Job logs carry
  the job class and job id. Passwords, tokens, e-mails, names and birth dates
  are filtered from parameters.
- Docker rotates container logs at 10 MB × 5 files per service.
- Maintenance job: idempotency records older than 24 h and sessions
  expired or revoked more than 7 days ago are deleted. Finished Solid Queue
  jobs are cleaned hourly.
- Audit events are append-only (enforced by a trigger) and kept
  indefinitely.

## Upgrading

```sh
git pull
scripts/backup.sh
docker compose up -d --build     # "migrate" applies pending migrations before backend/worker start
```

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `web` waits forever / `backend` unhealthy | `docker compose logs migrate backend`, usually a wrong `.env` value |
| 403 on every API call, page loads fine | The host is not in `APP_HOSTS` (Rails host authorization) |
| Login works but the session is lost immediately on HTTP | `SESSION_COOKIE_SECURE=true` without HTTPS |
| `A server is already running` | A stale pid file. The entrypoint removes it on start; recreate the container |
| Many `429 rate_limited` from one machine | Raise `API_RATE_LIMIT_PER_MINUTE` (load tests) or find the client |

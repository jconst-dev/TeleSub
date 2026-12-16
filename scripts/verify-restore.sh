#!/usr/bin/env bash
# Proves a backup is usable: restores it into a scratch database next to the
# live one and compares row counts and financial totals. Leaves live data
# untouched and drops the scratch database at the end.
#   scripts/verify-restore.sh <file.dump>
set -euo pipefail
cd "$(dirname "$0")/.."

file="${1:?usage: scripts/verify-restore.sh <file.dump>}"
scratch="telesub_restore_check"
query="SELECT json_build_object(
  'customers', (SELECT count(*) FROM customers),
  'subscriptions', (SELECT count(*) FROM subscriptions),
  'invoices', (SELECT count(*) FROM invoices),
  'invoice_items', (SELECT count(*) FROM invoice_items),
  'payments', (SELECT count(*) FROM payments),
  'audit_events', (SELECT count(*) FROM audit_events),
  'invoiced_cents', (SELECT COALESCE(sum(total_cents), 0) FROM invoices),
  'paid_cents', (SELECT COALESCE(sum(total_cents), 0) FROM invoices WHERE status = 'paid'),
  'schema_version', (SELECT max(version) FROM schema_migrations))"

psql_db() { docker compose exec -T db sh -c "psql -U \"\$POSTGRES_USER\" -d \"$1\" -At -c \"$2\"" </dev/null; }

docker compose exec -T db sh -c "dropdb -U \"\$POSTGRES_USER\" --if-exists $scratch && createdb -U \"\$POSTGRES_USER\" $scratch" </dev/null
docker compose exec -T db sh -c "pg_restore -U \"\$POSTGRES_USER\" -d $scratch --no-owner --no-privileges --exit-on-error" < "$file"

restored="$(psql_db "$scratch" "$query")"
docker compose exec -T db sh -c "dropdb -U \"\$POSTGRES_USER\" $scratch" </dev/null
echo "Restored backup: $restored"

live_db="$(docker compose exec -T db sh -c 'printf %s "$POSTGRES_DB"')"
live="$(psql_db "$live_db" "$query")"
echo "Live database:   $live"
if [ "$restored" = "$live" ]; then
  echo "OK: counts and totals match."
else
  echo "Counts differ from the live database (expected if data changed after the backup)." >&2
  exit 2
fi

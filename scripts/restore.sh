#!/usr/bin/env bash
# Restores a backup into a target database on the compose "db" service.
#   scripts/restore.sh <file.dump> <target-db>
# Restoring into the live database (POSTGRES_DB) stops the backend and worker,
# replaces all data and requires typing the database name to confirm.
set -euo pipefail
cd "$(dirname "$0")/.."

file="${1:?usage: scripts/restore.sh <file.dump> <target-db>}"
target="${2:?usage: scripts/restore.sh <file.dump> <target-db>}"
[ -f "$file" ] || { echo "No such file: $file" >&2; exit 1; }
[[ "$target" =~ ^[a-z_][a-z0-9_]*$ ]] || { echo "Invalid database name: $target" >&2; exit 1; }

if [ -f "$file.sha256" ]; then
  ( cd "$(dirname "$file")" && sha256sum -c "$(basename "$file").sha256" ) || { echo "Checksum mismatch." >&2; exit 1; }
fi

live="$(docker compose exec -T db sh -c 'printf %s "$POSTGRES_DB"' </dev/null)"
echo "Backup:  $file"
echo "Target:  $target$( [ "$target" = "$live" ] && echo '  (LIVE DATABASE: all current data will be replaced)')"
answer=""
read -r -p "Type the target database name to continue: " answer || true
[ "$answer" = "$target" ] || { echo "Aborted." >&2; exit 1; }

if [ "$target" = "$live" ]; then
  docker compose stop backend worker web
fi

docker compose exec -T db sh -c "dropdb -U \"\$POSTGRES_USER\" --if-exists \"$target\" && createdb -U \"\$POSTGRES_USER\" \"$target\"" </dev/null
docker compose exec -T db sh -c "pg_restore -U \"\$POSTGRES_USER\" -d \"$target\" --no-owner --no-privileges --exit-on-error" < "$file"
echo "Restored into $target."

if [ "$target" = "$live" ]; then
  docker compose up -d backend worker web
fi

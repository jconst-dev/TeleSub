#!/usr/bin/env bash
# Logical backup of the running database (custom format) into ./backups, with
# a SHA-256 checksum. Usage: scripts/backup.sh [output-dir]
set -euo pipefail
cd "$(dirname "$0")/.."

out_dir="${1:-backups}"
mkdir -p "$out_dir"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
file="$out_dir/telesub-$stamp.dump"

docker compose exec -T db sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --format=custom --no-owner --no-privileges' > "$file"
if [ ! -s "$file" ]; then
  echo "Backup failed: empty file." >&2
  rm -f "$file"
  exit 1
fi
( cd "$out_dir" && sha256sum "$(basename "$file")" > "$(basename "$file").sha256" )
chmod 600 "$file"
echo "Backup written: $file ($(du -h "$file" | cut -f1))"
echo "It contains personal data: store it encrypted and delete it when no longer needed."

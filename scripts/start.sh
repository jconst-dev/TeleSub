#!/usr/bin/env bash
# Builds and starts the stack. Migrations run in the one-shot "migrate" service
# before the API and the worker start.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  echo "Missing .env. Copy .env.example to .env and set the CHANGE_ME values first." >&2
  exit 1
fi
if grep -qE '^[^#]*=.*CHANGE_ME' .env; then
  echo ".env still contains CHANGE_ME placeholders; set real values first." >&2
  exit 1
fi

docker compose up -d --build "$@"
docker compose ps
echo
bind=$(sed -n 's/^WEB_BIND=//p' .env | tail -n 1)
port=$(sed -n 's/^WEB_PORT=//p' .env | tail -n 1)
echo "Web: http://${bind:-127.0.0.1}:${port:-3000}"
echo "First run? Create the administrator: docker compose run --rm backend ./bin/rails telesub:create_admin"

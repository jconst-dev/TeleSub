#!/usr/bin/env bash
# Stops the stack. Data stays in the "pgdata" volume (never removed here).
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose stop "$@"

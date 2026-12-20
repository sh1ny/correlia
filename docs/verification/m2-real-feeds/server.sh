#!/usr/bin/env bash
set -euo pipefail
: "${LAB:?Set LAB to the absolute path of the private lab directory}"
role=${1:-all}
case $role in all|api) ;; *) printf 'Use all or api\n' >&2; exit 64 ;; esac

fixtures=$(cd -- "$(dirname -- "$0")" && pwd)
export CORRELIA_INGEST_CONFIG="${CORRELIA_INGEST_CONFIG:-$fixtures/ingest.yml}"
export CORRELIA_INGEST_SECRETS="$LAB/secrets.json"
export CORRELIA_SECRET_KEY_FILE="$LAB/key"
export CORRELIA_DEAD_LETTER_CREDENTIALS_FILE="$LAB/operators.json"
export CORRELIA_DEMO_CONSOLE_DIR="$LAB/web"
export CORRELIA_EXIT_ON_STDIN_CLOSE=1
export SERVERPOD_API_SERVER_PORT=18080 SERVERPOD_API_SERVER_PUBLIC_PORT=18080
export SERVERPOD_INSIGHTS_SERVER_PORT=18081
export SERVERPOD_WEB_SERVER_PORT=18082 SERVERPOD_WEB_SERVER_PUBLIC_PORT=18082
export SERVERPOD_ALLOWED_ORIGINS=http://localhost:18082
export SERVERPOD_DATABASE_DATA_PATH="$LAB/pgdata"

cd "$fixtures/../../../correlia_server"
exec mise exec -- dart run bin/main.dart --mode development --apply-migrations \
  --process-role="$role" >"$LAB/server-$role.log" 2>&1

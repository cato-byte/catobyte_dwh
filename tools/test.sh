#!/usr/bin/env bash
# Runs every test in Oracle Database Free, in Docker:
#   start Oracle (if needed) -> install utPLSQL (once) -> install the kit and the tests
#   -> run the tests -> run the retail example.
#
# Needs Docker on an x86-64 machine: Oracle Free does not start on some ARM kernels.
# CI runs this script; set KEEP=1 to leave the database running afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."

CONTAINER=${CONTAINER:-catobyte-dwh-oracle}
IMAGE=gvenzl/oracle-free:23-slim-faststart
UTPLSQL_VERSION=v3.2.4
DB=//localhost/FREEPDB1
SYS="sys/oracle@$DB as sysdba"
APP="dwh/dwh@$DB"

log() { printf '\n== %s\n' "$*"; }

start_oracle() {
  if ! docker ps --format '{{.Names}}' | grep -qx "$CONTAINER"; then
    log "Starting Oracle Database Free"
    docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
    docker run -d --name "$CONTAINER" --shm-size 1g \
      -e ORACLE_PASSWORD=oracle -e APP_USER=dwh -e APP_USER_PASSWORD=dwh "$IMAGE" >/dev/null
  fi
  for _ in $(seq 1 90); do
    docker logs "$CONTAINER" 2>&1 | grep -q "DATABASE IS READY TO USE" && return
    sleep 2
  done
  docker logs "$CONTAINER" | tail -20
  echo "Oracle did not start" >&2
  exit 1
}

query() { # query <connection> <sql>: prints the result, no headings
  printf 'SET HEADING OFF FEEDBACK OFF PAGESIZE 0\n%s\nEXIT\n' "$2" | docker exec -i "$CONTAINER" sqlplus -s -L "$1"
}

install_utplsql() {
  if [ "$(query "$SYS" "SELECT COUNT(*) FROM all_users WHERE username = 'UT3';" | tr -d '[:space:]')" = "1" ]; then
    return
  fi
  log "Installing utPLSQL $UTPLSQL_VERSION"
  local tmp
  tmp=$(mktemp -d)
  curl -sSL "https://github.com/utPLSQL/utPLSQL/releases/download/$UTPLSQL_VERSION/utPLSQL.tar.gz" | tar xz -C "$tmp"
  docker cp "$tmp/utPLSQL" "$CONTAINER:/tmp/utPLSQL"
  docker exec -u 0 "$CONTAINER" chmod -R a+rwX /tmp/utPLSQL
  docker exec -w /tmp/utPLSQL/source "$CONTAINER" sqlplus -s -L "$SYS" \
    @install_headless.sql ut3 Ut3_Test_2026 users > "$tmp/install.log" 2>&1 || true
  # The installer does not always return an error code: check that the framework works.
  if ! query "$APP" "SELECT ut.version() FROM dual;" | grep -q "v3"; then
    tail -60 "$tmp/install.log"
    echo "utPLSQL is not usable by the application user" >&2
    exit 1
  fi
  rm -rf "$tmp"
}

copy_sources() {
  docker exec "$CONTAINER" rm -rf /tmp/kit
  docker exec "$CONTAINER" mkdir -p /tmp/kit
  for dir in src tests examples; do
    docker cp "$dir" "$CONTAINER:/tmp/kit/"
  done
  # Files copied in keep the host owner: make them readable by the oracle user.
  docker exec -u 0 "$CONTAINER" chmod -R a+rX /tmp/kit
}

run_script() { # run_script <script>: runs a SQL script as the application user, from its own folder
  docker exec -w "/tmp/kit/$(dirname "$1")" "$CONTAINER" sqlplus -s -L "$APP" "@$(basename "$1")"
}

grant_privileges() {
  # Stored PL/SQL ignores roles: the kit creates tables at run time, so it needs direct grants.
  query "$SYS" "GRANT CREATE TABLE, CREATE SEQUENCE, CREATE VIEW, CREATE PROCEDURE TO dwh;
ALTER USER dwh QUOTA UNLIMITED ON users;" >/dev/null
}

start_oracle
install_utplsql
grant_privileges
copy_sources

log "Installing catobyte_dwh"
run_script src/install.sql

log "Installing the tests"
run_script tests/install.sql

log "Running the tests"
output=$(run_script tests/run.sql)
echo "$output"
summary=$(echo "$output" | grep -oE '[0-9]+ tests?, [0-9]+ failed, [0-9]+ errored' | tail -1)
[ -n "$summary" ] || { echo "no test summary found" >&2; exit 1; }
failed=$(echo "$summary" | awk '{print $3}')
errored=$(echo "$summary" | awk '{print $5}')

log "Running the retail example"
run_script examples/retail/demo.sql

if [ "${KEEP:-0}" != "1" ]; then
  docker rm -f "$CONTAINER" >/dev/null
fi

log "$summary"
[ "$failed" = "0" ] && [ "$errored" = "0" ]

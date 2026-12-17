#!/usr/bin/env bash
# sql_test/run.sh — builds a throwaway database from every migration meant for one server, in
# number order, then runs the test files. Part of: database tests (CLAUDE.md, Build order step 1).
#
# Usage: sql_test/run.sh [local|cloud]        (default: local)
# Needs: psql. Connection from the usual PG* variables; defaults to 127.0.0.1:54329, user postgres.
# The test database "fasolya_test" is DROPPED and built again on every run: never point this at a
# real database.
set -euo pipefail
cd "$(dirname "$0")/.."
SERVER="${1:-local}"
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
# DEVELOPMENT DATABASE RULE (CLAUDE.md section 4): this drops and rebuilds a database, so it runs only on this computer.
case "$PGHOST" in
  127.0.0.1|localhost|::1) ;;
  *) echo "Refusing to run: PGHOST=$PGHOST is not this computer. Tests run only on a local development database." >&2; exit 1 ;;
esac
DB=fasolya_test
PSQL=(psql -X -q -v ON_ERROR_STOP=1)

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB"
"${PSQL[@]}" -d "$DB" -c "ALTER DATABASE $DB SET app.origin = '$SERVER'" \
                      -c "ALTER DATABASE $DB SET timezone = 'UTC'"

# Each migration runs in its own transaction; the runner records it like the real one does.
for f in sql/migrations/[0-9][0-9][0-9][0-9]_*.sql; do
  base=$(basename "$f" .sql); version=$((10#${base%%_*})); name=${base#*_}
  runs_on=$(grep -m1 -E '^-- RUNS ON:' "$f" | sed -E 's/^-- RUNS ON:[[:space:]]*//' | awk '{print $1}')
  if [[ "$runs_on" == both || "$runs_on" == "$SERVER" ]]; then
    echo "== $base"
    "${PSQL[@]}" -d "$DB" -1 -f "$f" \
      -c "INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($version, '$name', '$runs_on', 'applied')"
  else
    echo "-- $base (not for $SERVER)"
    "${PSQL[@]}" -d "$DB" -c "INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($version, '$name', '$runs_on', 'not_for_this_server')"
  fi
done

# WHERE EACH TABLE EXISTS (sql/INDEX.md), read by the commit check's own code, for the SYNC QUEUE GUARD in 70_sync.sql:
# every table of this database is checked against the ONE list, never against a copy kept in a test
TABLE_GROUPS=$(python3 scripts/check-consistency.py --table-groups)
for t in sql_test/[0-9][0-9]_*.sql; do
  [[ -e "$t" ]] || continue
  echo "== test $(basename "$t")"
  "${PSQL[@]}" -d "$DB" -v table_groups="$TABLE_GROUPS" -f "$t"
done
echo "== test concurrency.sh"
sql_test/concurrency.sh
echo "== test unit_conversion.sh"
sql_test/unit_conversion.sh "$SERVER"
echo "All migrations and tests passed on a fresh '$SERVER' database."

#!/usr/bin/env bash
# scripts/restore-test.sh — proves that a nightly backup copy can really be brought back: opens it with the phrase the owner
# kept, and loads every row into a throwaway database that sql_test/run.sh cloud has just built from the migrations.
# Part of: the backup workflow (.github/workflows/backup.yml, its restore test, started by hand).
#
# Usage: RESTORE_PASSPHRASE=... scripts/restore-test.sh <copy.dump.gpg>
# Needs: gpg, and a pg_restore as new as the copy (PG_RESTORE names another one). Connection from the usual PG* variables, as
# sql_test/run.sh. Every table of the database "fasolya_test" is EMPTIED first; it refuses any host but this computer.
# Why the migrations build the tables and the copy brings only the rows: the copy is made without owners and rights
# (pg_dump --no-owner --no-privileges). Restored whole, every function would be open to everybody and run as whoever restored
# it. Example: a visitor could call close_bill at Riva's.
# What it prints: never a row, only table names, how many rows in all, and constraint names. Why: the repo is public, so
# anybody reads the workflow's log.
set -euo pipefail
copy="${1:?which copy? scripts/restore-test.sh <copy.dump.gpg>}"
[ -n "${RESTORE_PASSPHRASE:-}" ] || { echo "::error::RESTORE_PASSPHRASE is not set: type the phrase you kept (gh secret set RESTORE_PASSPHRASE --env backup)"; exit 1; }
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
case "$PGHOST" in 127.0.0.1|localhost|::1) ;; *) echo "Refusing: PGHOST=$PGHOST is not this computer." >&2; exit 1 ;; esac
DB=fasolya_test RESTORE="${PG_RESTORE:-pg_restore}"
SQL=(psql -X -q -At -v ON_ERROR_STOP=1 -d "$DB")
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

gpg --batch --yes --pinentry-mode loopback --passphrase-fd 3 --decrypt -o "$work/copy.dump" "$copy" 3<<<"$RESTORE_PASSPHRASE" 2>"$work/gpg.log" \
  || { echo "::error::This phrase does not open the copy (or the copy is broken). The backups cannot be used with it."; exit 1; }
echo "Opened with the phrase you typed."

# the rows the tests and migrations left are removed, so everything counted below came out of the copy
"${SQL[@]}" -c "DO \$\$ BEGIN EXECUTE (SELECT 'TRUNCATE ' || string_agg(format('%I.%I', schemaname, tablename), ', ') FROM pg_tables WHERE schemaname = 'public'); END \$\$"
# The CHECKs added for new rows only (NOT VALID: SAFE CONSTRAINT RULE, CLAUDE.md section 4) are set aside while loading, then put
# back as they were. Why: to a load every row is new, and old rows may break them. Example: six development customers made
# before 0291 have no nickname, and the whole copy stopped at them (2026-12-22).
new_only="FROM pg_constraint WHERE connamespace = 'public'::regnamespace AND contype = 'c' AND NOT convalidated"
"${SQL[@]}" -c "SELECT format('ALTER TABLE %s ADD CONSTRAINT %I %s;', conrelid::regclass, conname, pg_get_constraintdef(oid)) $new_only" > "$work/put-back.sql"
"${SQL[@]}" -c "SELECT format('ALTER TABLE %s DROP CONSTRAINT %I;', conrelid::regclass, conname) $new_only" > "$work/set-aside.sql"
"${SQL[@]}" -1 -f "$work/set-aside.sql"
# triggers off while loading: the copy already holds what they wrote; every other CHECK and UNIQUE still tests each row
if ! "$RESTORE" --data-only --schema=public --disable-triggers --exit-on-error -d "$DB" "$work/copy.dump" 2>"$work/restore.log"; then
  echo "::error::The copy opened, but its rows did not load. The lines below name the table or rule (never a row):"
  grep -oE 'ERROR: +.*(violates|does not exist).*' "$work/restore.log" || echo "another cause: run it on a development copy on your own computer to read it"
  exit 1
fi
"${SQL[@]}" -1 -f "$work/put-back.sql"
read -r tables rows newest < <("${SQL[@]}" -F ' ' -c "SELECT count(*), sum((xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM %I.%I', schemaname, tablename), false, true, '')))[1]::text::bigint), (SELECT coalesce(max(version), 0) FROM public.schema_migration) FROM pg_tables WHERE schemaname = 'public'")
[ "$newest" -gt 0 ] || { echo "::error::The copy holds no migration list: it is not a Fasolya database"; exit 1; }
# the owners' and customers' logins are Supabase's own table (auth.users), which this database does not have: only counted
logins=$("$RESTORE" --data-only --schema=auth --table=users -f - "$work/copy.dump" | awk '/^COPY /{c=1;next} /^\\\.$/{c=0} c{n++} END{print n+0}')
[ "$logins" -gt 0 ] || { echo "::error::The copy holds no logins (auth.users)"; exit 1; }
echo "Restored: $tables tables, $rows rows, newest migration $newest; the logins are in the copy too."

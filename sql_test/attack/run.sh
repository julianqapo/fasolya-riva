#!/usr/bin/env bash
# sql_test/attack/run.sh — runs the attack suite (pgTAP files in this folder). Part of: database tests
# (CLAUDE.md, Build order step 1). Every file runs in one transaction that ends with ROLLBACK, so no
# database keeps any test row, helper or extension.
#
# Usage: sql_test/attack/run.sh          the local throwaway database fasolya_test, built by
#                                        `sql_test/run.sh cloud` (refuses any host but this computer)
#        sql_test/attack/run.sh dev      the development Supabase project only: reads FASOLYA_DEV_DB_URL
#                                        from the repo's .env (git-ignored) and refuses any URL that is not the dev
#                                        project (DEVELOPMENT DATABASE RULE, CLAUDE.md section 4)
#        ... [file ...]                  only these files (e.g. 07_input_abuse.sql)
# Result: every "not ok" fails the run, except tests marked TODO (known bugs, README.md "Expected to fail");
# a TODO that passes is reported, so a fixed bug is noticed and its TODO removed.
set -euo pipefail
cd "$(dirname "$0")"
DEV_REF=ujnhhywkyiucczmmgtto   # the "fasolya" project, confirmed development-only by the owner on 2026-11-22
TARGET=local
if [[ "${1:-}" == dev ]]; then TARGET=dev; shift; fi

if [[ $TARGET == dev ]]; then
  # only this one line is read from .env, so its other values are never run as shell code
  FASOLYA_DEV_DB_URL=$(sed -nE 's/^FASOLYA_DEV_DB_URL=["'\'']?([^"'\'']*)["'\'']?[[:space:]]*$/\1/p' ../../.env 2>/dev/null | tail -1)
  [[ -n "$FASOLYA_DEV_DB_URL" ]] || { echo "Missing FASOLYA_DEV_DB_URL=... in the repo's .env" >&2; exit 1; }
  [[ "${FASOLYA_DEV_DB_URL:-}" == *"$DEV_REF"* ]] || { echo "Refusing: FASOLYA_DEV_DB_URL is not the dev project $DEV_REF." >&2; exit 1; }
  CONN=("$FASOLYA_DEV_DB_URL")
else
  export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
  case "$PGHOST" in 127.0.0.1|localhost|::1) ;; *) echo "Refusing: PGHOST=$PGHOST is not this computer." >&2; exit 1 ;; esac
  CONN=(-d fasolya_test)
fi

files=("$@"); [[ ${#files[@]} -gt 0 ]] || files=([0-9][0-9]*_*.sql)   # two digits, then three from 100 on
fail=0; todo=0; fixed=0; total=0
# STORED TOTALS CHECK (owner, 2026-12-10): every file also checks, just before its finish(), that every stored total
# (business_customer.debt, business_summary.balance / tips / debt / customer_debt, reservation.paid and final_total,
# invoice and supplier totals, stock left) still equals what its rows add up to (atk.drift: fn_reconcile_find for each
# business and kind). Why: a test that checks only the rows passes while a stored total is wrong. Example: a debt paid with
# $3.82 back left business_customer.debt = 4.2 while the rows said 0, and every test passed. The check is added here,
# not in each file, so no new file can forget it; a file without its one "SELECT * FROM finish();" line fails.
# REPEATABLE READ (owner, 2026-12-27): each file's transaction takes one frozen snapshot at BEGIN so concurrent writes
# from background cron jobs or dev users on the shared development Supabase database cannot change atk.fp() mid-test
# and cause false "(DATA CHANGED)" failures (e.g. 55_list_inputs.sql failing at 02:40 when a background job committed).
# Applied on both local and dev so every attack file is also verified under REPEATABLE READ on the throwaway database.
DRIFT="SELECT is(atk.drift(), '', 'STORED TOTALS: every stored total equals what its rows add up to (run.sh)');"
for f in "${files[@]}"; do
  if [[ $(grep -c '^BEGIN;$' "$f") -ne 1 ]]; then
    echo "== $f: needs exactly one line 'BEGIN;' (run.sh sets REPEATABLE READ on it)"; fail=$((fail + 1)); continue
  fi
  if [[ $(grep -c '^SELECT \* FROM finish();$' "$f") -ne 1 ]]; then
    echo "== $f: needs exactly one line 'SELECT * FROM finish();' (the stored totals check goes before it)"; fail=$((fail + 1)); continue
  fi
  out=$(sed -e 's/^BEGIN;$/BEGIN ISOLATION LEVEL REPEATABLE READ;/' -e "s/^SELECT \* FROM finish();\$/$DRIFT SELECT * FROM finish();/" "$f" | psql -X -q -At -v ON_ERROR_STOP=1 "${CONN[@]}" -f - 2>&1) \
    || { echo "== $f: ERROR"; echo "$out" | tail -15; fail=$((fail + 1)); continue; }
  n=$(grep -cE '^(not )?ok ' <<<"$out" || true)
  bad=$(grep -E '^not ok ' <<<"$out" | grep -v '# TODO' || true)
  t=$(grep -cE '^not ok .*# TODO' <<<"$out" || true)
  fx=$(grep -E '^ok .*# TODO' <<<"$out" || true)
  total=$((total + n)); todo=$((todo + t))
  echo "== $f: $n tests, $t known bugs (TODO)"
  # sed, not head: head stops reading after 20 lines, grep then dies of a broken pipe, and pipefail + set -e ended the whole
  # run there, so every file after one with many failures was never run (dev database, 2026-12-20)
  if [[ -n "$bad" ]]; then echo "$bad"; grep -E '^#' <<<"$out" | grep -vE '^# (TODO|Looks)' | sed -n '1,20p'; fail=$((fail + $(wc -l <<<"$bad"))); fi
  if [[ -n "$fx" ]]; then echo "   now PASSING (bug fixed? remove its TODO):"; echo "$fx"; fixed=$((fixed + $(wc -l <<<"$fx"))); fi
done
echo "Attack suite on $TARGET: $total tests, $fail failed, $todo known bugs still open, $fixed known bugs now passing."
[[ $fail -eq 0 ]]

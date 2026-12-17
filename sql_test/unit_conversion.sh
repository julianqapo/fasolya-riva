#!/usr/bin/env bash
# sql_test/unit_conversion.sh — what migration 0366 does to products that already exist (UNIT RULE). Every other test starts
# after all migrations, on a database with nothing to convert, so a conversion that fails on real rows passed them all. Here a
# throwaway database stops just before 0366, gets its products, and only then runs it. Part of: database tests.
# Why: the first 0366 stopped the whole release on one hybrid restaurant with one dish in portions, and no test saw it.
#
# Usage: sql_test/unit_conversion.sh [local|cloud]   (default: local; run by run.sh)
set -euo pipefail
cd "$(dirname "$0")/.."
SERVER="${1:-local}"
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
# DEVELOPMENT DATABASE RULE (CLAUDE.md section 4): this drops and rebuilds a database, so it runs only on this computer.
case "$PGHOST" in
  127.0.0.1|localhost|::1) ;;
  *) echo "Refusing to run: PGHOST=$PGHOST is not this computer. Tests run only on a local development database." >&2; exit 1 ;;
esac
BEFORE=fasolya_test_before_0366 AFTER=fasolya_test_after_0366
M=sql/migrations/0366_unit_piece_kilo_litre.sql
PSQL=(psql -X -q -At -v ON_ERROR_STOP=1)
drop_all() { PGOPTIONS='-c client_min_messages=warning' "${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $AFTER" -c "DROP DATABASE IF EXISTS $BEFORE"; }
trap drop_all EXIT
drop_all
settings() { "${PSQL[@]}" -d postgres -c "ALTER DATABASE $1 SET app.origin = '$SERVER'" -c "ALTER DATABASE $1 SET timezone = 'UTC'"; }
"${PSQL[@]}" -d postgres -c "CREATE DATABASE $BEFORE"; settings "$BEFORE"
for f in sql/migrations/[0-9][0-9][0-9][0-9]_*.sql; do
  [[ "$f" < "$M" ]] || break
  runs_on=$(grep -m1 -E '^-- RUNS ON:' "$f" | sed -E 's/^-- RUNS ON:[[:space:]]*//' | awk '{print $1}')
  if [[ "$runs_on" == both || "$runs_on" == "$SERVER" ]]; then "${PSQL[@]}" -d "$BEFORE" -1 -f "$f" >/dev/null 2>&1; fi
done
# the two test businesses, each with its burger (product 1001, with a kitchen cost) in portions, as every restaurant had before 0366
"${PSQL[@]}" -d "$BEFORE" -f sql_test/00_test_helpers.sql -f sql_test/01_two_businesses.sql >/dev/null 2>&1
"${PSQL[@]}" -d "$BEFORE" -c "SET session_replication_role = replica; UPDATE public.product SET unit = 'portion' WHERE id = 1001"

fail=0
check() { if [[ "$2" == "$3" ]]; then echo "ok  $1"; else echo "not ok  $1: have '$2', want '$3'"; fail=1; fi; }
# a fresh copy, changed by the SQL given (as the database was found: no trigger runs), then the migration
copy() { "${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $AFTER" -c "CREATE DATABASE $AFTER TEMPLATE $BEFORE" 2>/dev/null; settings "$AFTER"
  "${PSQL[@]}" -d "$AFTER" -c "SET session_replication_role = replica; $1" >/dev/null; }
migrate() { "${PSQL[@]}" -d "$AFTER" -1 -f "$M" 2>&1 >/dev/null || true; }
units() { "${PSQL[@]}" -d "$AFTER" -c "SELECT string_agg(id_business || ':' || unit, ' ' ORDER BY id_business) FROM public.product WHERE id = 1001"; }
money() { "${PSQL[@]}" -d "$AFTER" -c "SELECT md5(string_agg(t::text, '' ORDER BY t::text)) FROM (SELECT to_jsonb(f) t FROM public.product_finish f
  UNION ALL SELECT to_jsonb(p) FROM public.product_price p UNION ALL SELECT to_jsonb(c) FROM public.product_prep c
  UNION ALL SELECT to_jsonb(h) FROM public.product_price_history h UNION ALL SELECT to_jsonb(p) - 'unit' FROM public.product p) x"; }
TRUTH=$([[ "$SERVER" == local ]] && echo hybrid || echo cloud)   # the mode whose rows this server may write
OTHER=$([[ "$SERVER" == local ]] && echo cloud || echo hybrid)

copy ""; WAS=$(money); OUT=$(migrate)
check "UC01 a dish in portions with a cost becomes piece" "$OUT$(units)" "1:piece 2:piece"
check "UC02 no stock, price or cost changed" "$(money)" "$WAS"
check "UC03 every product trigger is on again" "$("${PSQL[@]}" -d "$AFTER" -c "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.product'::regclass AND NOT tgisinternal AND tgenabled <> 'O'")" "0"
copy "UPDATE public.product SET unit = 'tray' WHERE id IN (1000, 1001)"; OUT=$(migrate)
check "UC04 a tray with batches becomes piece" "$OUT$(units)" "1:piece 2:piece"
copy "UPDATE public.business SET sync_type = '$OTHER' WHERE id = 2"; OUT=$(migrate)
check "UC05 a business that writes on the other server never stops the update and is left to it" "$OUT$(units)" "1:piece 2:portion"
copy "UPDATE public.business SET closed_at = now() WHERE id = 2"; OUT=$(migrate)
check "UC06 a closed business never stops the update" "$OUT$(units)" "1:piece 2:piece"
copy "UPDATE public.business_sync SET is_lockdown_mode = true WHERE id_business = 2"; OUT=$(migrate)
check "UC07 a business being moved never stops the update" "$OUT$(units)" "1:piece 2:piece"
copy "UPDATE public.product SET unit = 'g' WHERE id_business = 2 AND id = 1000"; OUT=$(migrate)
check "UC08 a product in grams stops it with a clear message" "$(grep -c 'still counted in gram or millilitre, e.g. business 2, product 1000 (g)' <<<"$OUT")" "1"
check "UC08 and nothing was changed" "$(units)" "1:portion 2:portion"
copy "UPDATE public.product SET unit = 'ml', is_deleted = true, deleted_at = now() WHERE id_business = 2 AND id = 1000"; OUT=$(migrate)
check "UC09 a removed product in millilitres is history and stops nothing" "$OUT$(units)" "1:piece 2:piece"

if [[ "$SERVER" == local ]]; then
  copy "DELETE FROM public.sync_queue"; migrate
  check "UC10 the shop PC sends each changed product to the cloud" \
    "$("${PSQL[@]}" -d "$AFTER" -c "SELECT string_agg(table_name || ' ' || (payload ->> 'unit'), ', ' ORDER BY id) FROM public.sync_queue")" "product piece, product piece"
else
  # the other half: the cloud takes the shop PC's changed dish, also one with a cost and sales. It failed before: 0366 made the
  # unit lock again without "skip sync pushes", so the cloud answered PRODUCT_LOCKED and that shop's sync stopped
  SERVER_ID=4a5fc7a7-c363-e50c-764f-bce8bb17dfac
  copy "UPDATE public.business SET sync_type = 'hybrid' WHERE id = 2;
        INSERT INTO public.business_sync (id_business, id_local_server) VALUES (2, '$SERVER_ID') ON CONFLICT (id_business) DO UPDATE SET id_local_server = EXCLUDED.id_local_server"
  OUT=$(migrate); "${PSQL[@]}" -d "$AFTER" -1 -f sql/migrations/0368_sync_runs_name_checks.sql
  OUT+=$("${PSQL[@]}" -d "$AFTER" 2>&1 >/dev/null <<SQL || true
SELECT set_config('request.jwt.claims', '{"login_kind": "sync", "id_business": 2, "id_local_server": "$SERVER_ID", "sub": "cccccccc-0000-0000-0000-0000000000ff"}', false);
SELECT public.apply_sync_batch(jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', 'product', 'op', 'upsert',
  'payload', (SELECT to_jsonb(p) || '{"unit": "piece"}' FROM public.product p WHERE id_business = 2 AND id = 1001))));
SQL
)
  check "UC11 the cloud takes the shop PC's changed dish" "$OUT$(units)" "1:piece 2:piece"
fi
[[ $fail -eq 0 ]] || { echo "unit_conversion.sh failed on '$SERVER'" >&2; exit 1; }
echo "0366 changes existing products as the UNIT RULE says on a '$SERVER' database."

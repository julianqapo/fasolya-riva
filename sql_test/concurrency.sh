#!/usr/bin/env bash
# sql_test/concurrency.sh — two cashiers sell the LAST unit at the same moment, in two real database sessions.
# Exactly one sale may succeed; the other must wait for the first and then be refused with INSUFFICIENT_STOCK
# (LOCK BEFORE READ RULE). Runs after run.sh, on the database it built. Part of: database tests.
set -euo pipefail
cd "$(dirname "$0")/.."
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
# DEVELOPMENT DATABASE RULE (CLAUDE.md section 4): this drops and rebuilds a database, so it runs only on this computer.
case "$PGHOST" in
  127.0.0.1|localhost|::1) ;;
  *) echo "Refusing to run: PGHOST=$PGHOST is not this computer. Tests run only on a local development database." >&2; exit 1 ;;
esac
DB=fasolya_test
PSQL=(psql -X -q -At -v ON_ERROR_STOP=1 -d "$DB")
A_FILE=$(mktemp)
trap 'rm -f "$A_FILE"' EXIT
OWNER=$("${PSQL[@]}" -c "SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")
# one bottle of perfume, one unit in stock, and two open bills
"${PSQL[@]}" -c "INSERT INTO public.product (id, id_business, id_menu, name, unit, is_prepared)
                 VALUES (2000, 1, 1000, '{\"en\":\"Perfume\",\"ar\":\"-\",\"syr\":\"-\",\"ku\":\"-\"}', 'piece', false);
                 INSERT INTO public.product_price (id_business, id_product, price) VALUES (1, 2000, 90000);
                 INSERT INTO public.product_finish (id_business, id_product, source, quantity, item_left, cost, cost_base)
                 VALUES (1, 2000, 'production', 1, 0, 50000, 0);" >/dev/null
LOGIN="SELECT test.login(1, $OWNER); SET ROLE authenticated;"
B1=$("${PSQL[@]}" -c "$LOGIN SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation'" | tail -1)
B2=$("${PSQL[@]}" -c "$LOGIN SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation'" | tail -1)
# cashier A sells it and keeps the transaction open for 2 seconds; cashier B tries 0.5 s later
( "${PSQL[@]}" -c "BEGIN; $LOGIN SELECT public.send_order(gen_random_uuid(), $B1, '[{\"id_product\":2000,\"quantity\":1}]'); SELECT pg_sleep(2); COMMIT;" >/dev/null 2>&1 \
    && echo "A sold" || echo "A refused" ) > "$A_FILE" &
sleep 0.5
B_OUT=$("${PSQL[@]}" -c "$LOGIN SELECT public.send_order(gen_random_uuid(), $B2, '[{\"id_product\":2000,\"quantity\":1}]')" 2>&1 || true)
wait
A_OUT=$(cat "$A_FILE")
LEFT=$("${PSQL[@]}" -c "SELECT item_left FROM public.product WHERE id_business = 1 AND id = 2000")
SOLD=$("${PSQL[@]}" -c "SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_product = 2000 AND NOT is_deleted")
echo "cashier A: $A_OUT"
echo "cashier B: $(echo "$B_OUT" | grep -o 'INSUFFICIENT_STOCK\|insufficient stock[^\"]*' | head -1)"
if [[ "$A_OUT" == "A sold" && "$B_OUT" == *INSUFFICIENT_STOCK* && "$LEFT" == "0.000" && "$SOLD" == "1" ]]; then
  echo "ok  the last unit was sold once; the second cashier waited and was refused"
else
  echo "FAIL concurrency: A=[$A_OUT] B=[$B_OUT] left=$LEFT sold=$SOLD"; exit 1
fi

#!/usr/bin/env bash
# sql_test/attack/concurrency.sh — races between two real database sessions (attack plan section 5; LOCK BEFORE READ RULE).
# Each race: session A acts and keeps its transaction open for 1.5 s; session B tries 0.4 s later and must wait for A.
# Then one check must hold (only one of the two won, totals still add up, no deadlock).
# Runs on a copy of fasolya_test (build it first with sql_test/run.sh cloud), made and dropped here, on this computer only.
set -euo pipefail
cd "$(dirname "$0")"
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
case "$PGHOST" in 127.0.0.1|localhost|::1) ;; *) echo "Refusing: PGHOST=$PGHOST is not this computer." >&2; exit 1 ;; esac
DB=fasolya_race
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB TEMPLATE fasolya_test" >/dev/null
trap 'psql -X -q -d postgres -c "DROP DATABASE IF EXISTS '"$DB"'" >/dev/null' EXIT
P=(psql -X -q -At -v ON_ERROR_STOP=1 -d "$DB")
# the attack seed, committed this time (the database is a throwaway copy)
{ echo "BEGIN;"; echo "\\ir _setup.sql"; echo "COMMIT;"; } | "${P[@]}" -f - >/dev/null

fail=0; n=0
# race <label> <sql A> <sql B> <check: a query that returns t>
race() {
  local label=$1 a=$2 b=$3 check=$4 af; af=$(mktemp)
  ( "${P[@]}" -c "BEGIN; SET LOCAL search_path = public, extensions; SELECT 'A=' || ($a); SELECT pg_sleep(1.5); COMMIT;" 2>&1 | grep -o 'A=.*' > "$af" || true ) &
  sleep 0.4
  local bout; bout=$("${P[@]}" -c "SET search_path = public, extensions; SELECT 'B=' || ($b);" 2>&1 | grep -o 'B=.*\|ERROR.*' || true)
  wait
  local aout; aout=$(cat "$af"); rm -f "$af"
  local ok; ok=$("${P[@]}" -c "$check" 2>&1 || true)
  n=$((n + 1))
  if [[ "$ok" == "t" ]]; then echo "ok $n - $label   ($aout, $bout)"; else echo "not ok $n - $label   ($aout, $bout, check=$ok)"; fail=$((fail + 1)); fi
}
R="atk.run"
OWN901="atk.owner(901)"; ALL901="atk.staff(901, 5003)"; ALL902="atk.staff(902, 5003)"

# 1. two tablets approve the same app order
"${P[@]}" -c "SELECT atk.val(atk.cust(atk.c(5)), \$\$SELECT public.checkout_order('f0000000-0000-4000-8000-000000000001', 901, '[{\"id_product\":5001,\"quantity\":1}]', 'takeaway', 5000, NULL)\$\$)" >/dev/null
GRP=$("${P[@]}" -c "SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) LIMIT 1")
race "two approvals of one app order: one bill" \
  "$R($ALL901, 'SELECT public.approve_online_order_cloud(''$GRP'')')" "$R($ALL901, 'SELECT public.approve_online_order_cloud(''$GRP'')')" \
  "SELECT count(*) = 1 FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending IN (SELECT id FROM public.reservation_order_pending WHERE order_group = '$GRP')"

# 2. two cashiers open a bill on the same free table
"${P[@]}" -c "SELECT atk.val($OWN901, \$\$SELECT public.create_place(gen_random_uuid(), 61)\$\$)" >/dev/null
PL=$("${P[@]}" -c "SELECT id FROM public.place WHERE id_business = 901 AND number = 61")
race "open_bill on the same table twice: one open bill" \
  "$R($ALL901, 'SELECT public.open_bill(gen_random_uuid(), $PL, ''on_site'')')" "$R($ALL901, 'SELECT public.open_bill(gen_random_uuid(), $PL, ''on_site'')')" \
  "SELECT count(*) = 1 FROM public.reservation WHERE id_business = 901 AND id_place = $PL AND NOT is_discharged"

# 3. two tablets open the same booking's deposit bill
race "open_booking_bill twice: one bill" \
  "$R($ALL902, 'SELECT public.open_booking_bill(5000)')" "$R($ALL902, 'SELECT public.open_booking_bill(5000)')" \
  "SELECT count(*) = 1 FROM public.reservation WHERE id_business = 902 AND id_booking = 5000"

# 4. two refunds of the whole bill at the same second
"${P[@]}" -c "SELECT atk.val($ALL902, \$\$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash')\$\$)" >/dev/null
race "two full refunds of one closed bill: one refund" \
  "$R($ALL902, 'SELECT public.refund_bill(gen_random_uuid(), 5000, 1500, ''cash'', ''a'')')" "$R($ALL902, 'SELECT public.refund_bill(gen_random_uuid(), 5000, 1500, ''cash'', ''b'')')" \
  "SELECT final_total = 0 AND paid = 0 FROM public.reservation WHERE id_business = 902 AND id = 5000"

# 5. the last debt paid twice
"${P[@]}" -c "SELECT atk.val($ALL902, 'SELECT public.close_bill(gen_random_uuid(), 5001, ''debt'', p_id_business_customer => 5000)')" >/dev/null
race "two payments of the same last debt: paid once" \
  "$R($ALL902, 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1500, 5000, ''cash'')')" \
  "$R($ALL902, 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1500, 5000, ''cash'')')" \
  "SELECT debt = 0 FROM public.business_customer WHERE id_business = 902 AND id = 5000"

# 6. the same request key sent twice at once ("Try again" while the first is still running)
race "same request key at the same second: saved once" \
  "$R($OWN901, 'SELECT public.record_add_take_money(''f0000000-0000-4000-8000-0000000000aa'', 1000, 5000)')" \
  "$R($OWN901, 'SELECT public.record_add_take_money(''f0000000-0000-4000-8000-0000000000aa'', 1000, 5000)')" \
  "SELECT count(*) = 1 FROM public.add_take_money WHERE id_business = 901 AND amount = 1000"

# 7. a cost correction while a sale takes from the same batch
race "correct_batch while a sale runs: totals still add up" \
  "$R(atk.owner(903), 'SELECT public.correct_batch(5000, 7, 6300, ''supplier charged 6,300'')')" "$R(atk.staff(903, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{\"id_product\":5000,\"quantity\":3}]'')')" \
  "SELECT atk.drift() = ''"

# 8. dollar payments with dinar change on two bills at once (both lock the IQD and USD drawers: no deadlock)
"${P[@]}" -c "SELECT atk.val(atk.owner(904), 'SELECT public.record_add_take_money(gen_random_uuid(), 10000, 5000)')" >/dev/null
race "two payments with change in another currency: both saved, no deadlock" \
  "$R(atk.staff(904, 5003), 'SELECT public.record_payment(gen_random_uuid(), 5000, 200, 5001, ''cash'', 1120, 5000)')" \
  "$R(atk.staff(904, 5003), 'SELECT public.record_payment(gen_random_uuid(), 5001, 200, 5001, ''cash'', 1120, 5000)')" \
  "SELECT count(*) = 2 FROM public.reservation_transaction WHERE id_business = 904 AND type = 'payment' AND id_currency = 5001 AND id_reversed_transaction IS NULL"

# 9. two people gift the same wish
"${P[@]}" -c "SELECT atk.val(atk.cust(atk.c(1)), 'SELECT public.create_gift_wish(901, 5001)')" >/dev/null
W=$("${P[@]}" -c "SELECT max(id) FROM public.reservation_order_pending WHERE id_customer = atk.c(1)")
race "two gifters on one wish: one gifter" \
  "$R(atk.cust(atk.c(2)), 'SELECT public.gift_wish(901, $W)')" "$R(atk.cust(atk.c(2)), 'SELECT public.gift_wish(901, $W)')" \
  "SELECT count(*) = 1 FROM public.reservation_order_pending WHERE id = $W AND id_customer_gifter IS NOT NULL"

# 10. two sign-ups take the same link name: one business
"${P[@]}" -c "INSERT INTO auth.users (id, email, email_confirmed_at) VALUES ('00000000-0000-4000-8000-0000000000f1', 'f1@atk.test', now()), ('00000000-0000-4000-8000-0000000000f2', 'f2@atk.test', now())" >/dev/null
race "two sign-ups with the same link name: one business" \
  "(SELECT set_config('request.headers', '{\"origin\":\"https://hotel.fasolya.com\"}', true)) || $R(atk.cust('00000000-0000-4000-8000-0000000000f1'), 'SELECT public.register_business(''A'', ''atk-race'', ''Asia/Baghdad'', ''IQD'', ''IQD'')')" \
  "(SELECT set_config('request.headers', '{\"origin\":\"https://hotel.fasolya.com\"}', true)) || $R(atk.cust('00000000-0000-4000-8000-0000000000f2'), 'SELECT public.register_business(''B'', ''atk-race'', ''Asia/Baghdad'', ''IQD'', ''IQD'')')" \
  "SELECT count(*) = 1 FROM public.business WHERE organization_slug = 'atk-race'"

# 11. a permission given while the owner suspends the same member
race "permission granted while the member is suspended: suspension wins, no lost update" \
  "$R(atk.owner(902), 'SELECT public.update_staff(5001, ''waiter'', NULL, false, NULL)')" \
  "$R($ALL902, 'SELECT public.set_staff_permission(5001, (SELECT id FROM public.access_list WHERE code = ''give_discount''), true)')" \
  "SELECT NOT is_active FROM public.staff WHERE id_business = 902 AND id = 5001"

# 12. two receptionists book the same hotel room for overlapping nights (BOOKING OVERLAP RULE): one booking
race "two overlapping bookings of one room at the same second: one booking" \
  "$R(atk.staff(904, 5001), 'SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval ''30 days'', 1, ''RaceA'', NULL, now() + interval ''32 days'')')" \
  "$R(atk.staff(904, 5001), 'SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval ''31 days'', 1, ''RaceB'', NULL, now() + interval ''33 days'')')" \
  "SELECT count(*) = 1 FROM public.booking WHERE id_business = 904 AND booker_name IN ('RaceA', 'RaceB')"

# 13. one account scans tables at two businesses at the same second (ONE PLACE RULE, 0105): one open join
T901=$("${P[@]}" -c "SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000")
T904=$("${P[@]}" -c "SELECT join_token FROM public.reservation WHERE id_business = 904 AND id = 5000")
race "one customer joins tables at two businesses at once: one open join" \
  "$R(atk.cust(atk.c(5)), 'SELECT public.join_reservation(901, 5000, ''$T901'')')" \
  "$R(atk.cust(atk.c(5)), 'SELECT public.join_reservation(904, 5000, ''$T904'')')" \
  "SELECT count(*) = 1 FROM public.join_table WHERE id_customer = atk.c(5) AND NOT is_discharged"

# 14. two waiters send the same two items in opposite order at the same second (SEND ORDER RULE, 0107): both sends saved
#     whole, no deadlock (send_order locks the products of a send in product-id order)
B14=$("${P[@]}" -c "SELECT atk.val($ALL902, \$\$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')\$\$) ->> 'id_reservation'")
race "two sends with the same items in opposite order: both saved, no deadlock" \
  "$R($ALL902, 'SELECT public.send_order(gen_random_uuid(), $B14, ''[{\"id_product\":5000,\"quantity\":1,\"note\":\"race14\"},{\"id_product\":5001,\"quantity\":1,\"note\":\"race14\"}]'')')" \
  "$R($ALL902, 'SELECT public.send_order(gen_random_uuid(), $B14, ''[{\"id_product\":5001,\"quantity\":1,\"note\":\"race14\"},{\"id_product\":5000,\"quantity\":1,\"note\":\"race14\"}]'')')" \
  "SELECT count(*) = 4 AND atk.drift() = '' FROM public.reservation_order WHERE id_business = 902 AND id_reservation = $B14 AND note = 'race14' AND parent_order_id IS NULL"

# 15. Sara asks Omar to chat while Omar taps "Leave table" at the same second (CUSTOMER CHAT RULE, LOCK BEFORE READ RULE,
#     0109): no chat is left with someone who has left. Failed before 0109: request_chat checked Omar's seat before any lock
#     and leave_table took no lock Sara's request waited for, so the chat was saved after Omar's leave had deleted his chats.
O15=dddddddd-0000-4000-8000-0000000000b1; S15=dddddddd-0000-4000-8000-0000000000b2
"${P[@]}" -c "SELECT atk.val(atk.cust('$O15'), \$\$SELECT public.register_customer('Omar R', 'omarr')\$\$)" >/dev/null
"${P[@]}" -c "SELECT atk.val(atk.cust('$S15'), \$\$SELECT public.register_customer('Sara R', 'sarar')\$\$)" >/dev/null
B15=$("${P[@]}" -c "SELECT atk.val($ALL901, \$\$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')\$\$) ->> 'id_reservation'")
T15=$("${P[@]}" -c "SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = $B15")
J15=$("${P[@]}" -c "SELECT atk.val(atk.cust('$O15'), 'SELECT public.join_reservation(901, $B15, ''$T15'')') ->> 'id_join_table'")
"${P[@]}" -c "SELECT atk.val(atk.cust('$S15'), 'SELECT public.join_reservation(901, $B15, ''$T15'')')" >/dev/null
race "a chat asked while the other person leaves: no chat left with someone who left" \
  "$R(atk.cust('$O15'), 'SELECT public.leave_table(901)')" \
  "$R(atk.cust('$S15'), 'SELECT public.request_chat(901, $J15)')" \
  "SELECT NOT EXISTS (SELECT 1 FROM public.customer_chat WHERE id_business = 901 AND '$O15' IN (id_customer_requester, id_customer_receiver))"

# 16. Sara scans a table at another business while the cashier closes the table she sat at with Omar, who has a chat with
#     her (LOCK BEFORE READ RULE, 0111): both succeed, no deadlock. To hit the exact moment, this throwaway copy pauses the
#     bill close for 1.5 s right after it deletes the Omar-Sara chat (a test-only trigger, only for the session that asks).
#     Failed before 0111: the close held the chat and waited for Sara's old seat, the scan held that seat and waited for the
#     chat, and Postgres killed one of them (40P01).
"${P[@]}" -c "
CREATE FUNCTION public.race_pause() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS \$f\$
BEGIN
  IF pg_catalog.current_setting('race.pause', true) = 'on' THEN
    PERFORM pg_catalog.set_config('race.pause', 'off', true); PERFORM pg_catalog.pg_sleep(1.5);
  END IF;
  RETURN OLD;
END \$f\$;
GRANT EXECUTE ON FUNCTION public.race_pause() TO PUBLIC;
CREATE TRIGGER trg_race_pause AFTER DELETE ON public.customer_chat FOR EACH ROW EXECUTE FUNCTION public.race_pause();" >/dev/null
O16=dddddddd-0000-4000-8000-0000000000b3; S16=dddddddd-0000-4000-8000-0000000000b4
"${P[@]}" -c "SELECT atk.val(atk.cust('$O16'), \$\$SELECT public.register_customer('Omar D', 'omard')\$\$)" >/dev/null
"${P[@]}" -c "SELECT atk.val(atk.cust('$S16'), \$\$SELECT public.register_customer('Sara D', 'sarad')\$\$)" >/dev/null
B16=$("${P[@]}" -c "SELECT atk.val($ALL901, \$\$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')\$\$) ->> 'id_reservation'")
T16=$("${P[@]}" -c "SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = $B16")
J16=$("${P[@]}" -c "SELECT atk.val(atk.cust('$O16'), 'SELECT public.join_reservation(901, $B16, ''$T16'')') ->> 'id_join_table'")
"${P[@]}" -c "SELECT atk.val(atk.cust('$S16'), 'SELECT public.join_reservation(901, $B16, ''$T16'')')" >/dev/null
"${P[@]}" -c "SELECT atk.val(atk.cust('$S16'), 'SELECT public.request_chat(901, $J16)')" >/dev/null
race "a bill closes while one of its people scans at another business: both done, no deadlock" \
  "pg_catalog.set_config('race.pause', 'on', true) || $R($OWN901, 'SELECT public.close_bill(gen_random_uuid(), $B16)')" \
  "$R(atk.cust('$S16'), 'SELECT public.join_reservation(904, 5000, ''$T904'')')" \
  "SELECT (SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = $B16)
      AND EXISTS (SELECT 1 FROM public.join_table WHERE id_business = 904 AND id_customer = '$S16' AND NOT is_discharged)"

# 17. two payments of one business confirmed at the same second (SUBSCRIPTION RULE, LOCK BEFORE READ RULE, 0114): two months
#     one after the other, the paid time 2 months later; never both starting from the same old end (one month lost).
#     Called as the database owner: the race is about the locks, not who may call (attack/23_subscription.sql, S05).
U17=$("${P[@]}" -c "SELECT subscribed_until FROM public.business WHERE id = 903")
PAY17="public.record_subscription_payment(903, sp.id, %L, sp.fee, sp.currency_code)::text FROM public.subscription_plan sp WHERE sp.is_default"
race "two payments at the same second: two months in a row" \
  "(SELECT ${PAY17//%L/'race_17_a'})" "(SELECT ${PAY17//%L/'race_17_b'})" \
  "SELECT (SELECT subscribed_until FROM public.business WHERE id = 903) = '$U17'::timestamptz + interval '1 month' + interval '1 month'
      AND (SELECT count(*) FROM public.business_subscription WHERE id_business = 903 AND payment_ref LIKE 'race_17_%') = 2"

# 18. a menu section removed while a product is added to it at the same second (SECTION EMPTY RULE, 0123): never an
#     active product left in a removed section. Through the functions (they also take the business lock).
S18=$("${P[@]}" -c "SELECT atk.val($OWN901, \$\$SELECT public.create_menu(gen_random_uuid(), '{\"en\":\"Race bar\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}')\$\$) ->> 'id'")
race "remove a section while a product is added to it: never a product in a removed section" \
  "$R($OWN901, 'SELECT public.update_menu($S18, ''{\"en\":\"Race bar\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}'', true)')" \
  "$R($OWN901, 'SELECT public.create_product(gen_random_uuid(), $S18, ''{\"en\":\"Race beer\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}'', ''piece'')')" \
  "SELECT NOT EXISTS (SELECT 1 FROM public.menu m JOIN public.product p ON p.id_business = m.id_business AND p.id_menu = m.id
      WHERE m.id_business = 901 AND m.id = $S18 AND m.is_deleted AND NOT p.is_deleted)"

# 19. the same race written straight into the tables, past the functions and the business lock (DATABASE IS THE GATE):
#     the guards' own locks (the section's row, FOR SHARE from the product guard) make one of the two wait and refuse.
"${P[@]}" -c "CREATE FUNCTION atk.exec(p_sql text) RETURNS text LANGUAGE plpgsql AS \$f\$ BEGIN EXECUTE p_sql; RETURN 'saved'; END \$f\$" >/dev/null
S19=$("${P[@]}" -c "SELECT atk.val($OWN901, \$\$SELECT public.create_menu(gen_random_uuid(), '{\"en\":\"Race grill\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}')\$\$) ->> 'id'")
race "a product inserted while its section is removed, both straight in the tables: one refused" \
  "atk.exec('INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (901, $S19, ''{\"en\":\"Race steak\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}'', ''portion'', true)')" \
  "atk.exec('UPDATE public.menu SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = $S19')" \
  "SELECT NOT EXISTS (SELECT 1 FROM public.menu m JOIN public.product p ON p.id_business = m.id_business AND p.id_menu = m.id
      WHERE m.id_business = 901 AND m.id = $S19 AND m.is_deleted AND NOT p.is_deleted)"
S19B=$("${P[@]}" -c "SELECT atk.val($OWN901, \$\$SELECT public.create_menu(gen_random_uuid(), '{\"en\":\"Race tea\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}')\$\$) ->> 'id'")
race "a section removed while a product is inserted into it, both straight in the tables: one refused" \
  "atk.exec('UPDATE public.menu SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = $S19B')" \
  "atk.exec('INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (901, $S19B, ''{\"en\":\"Race chai\",\"ar\":\"\",\"syr\":\"\",\"ku\":\"\"}'', ''piece'', true)')" \
  "SELECT NOT EXISTS (SELECT 1 FROM public.menu m JOIN public.product p ON p.id_business = m.id_business AND p.id_menu = m.id
      WHERE m.id_business = 901 AND m.id = $S19B AND m.is_deleted AND NOT p.is_deleted)"

# 21. Riva switches back to the cloud (0142: her shared id counters move, each table locked for a moment) while the shop
#     903 opens a bill at the same second: the shop waits that moment and saves, Riva's switch finishes, no deadlock
"${P[@]}" -c "UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901" >/dev/null
"${P[@]}" -c "SELECT atk.val(atk.owner_email(901, '0', 'otp'), \$\$SELECT public.request_mode_switch('cloud')\$\$)" >/dev/null
race "another business saves while a switch moves the shared counters: it waits a moment and saves" \
  "$R(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.switch_step(''finish_to_cloud'')')" \
  "$R(atk.staff(903, 5003), 'SELECT public.open_bill(gen_random_uuid(), NULL, ''takeaway'')')" \
  "SELECT (SELECT sync_type = 'cloud' FROM public.business WHERE id = 901)
      AND (SELECT count(*) = 1 FROM public.reservation WHERE id_business = 903 AND order_type = 'takeaway' AND NOT is_discharged)"

# 22. on a shop PC, two guesses at one username at the same second from two new addresses, 19 wrong tries already saved: one is
#     answered (the 20th), the other waits for it and is slowed (0397, LOGIN TRY LIMIT RULE point 7)
"${P[@]}" -c "INSERT INTO public.login_attempt (ip, organization_slug, username) SELECT ('10.30.0.' || g)::inet, 'atk-rest', 'waiter' FROM generate_series(1, 19) g" >/dev/null
GUESS() { echo "set_config('app.origin', 'local', true) || ' ' || (atk.val('{\"role\":\"fasolya_login\"}', 'SELECT public.check_staff_password(''atk-rest'', ''waiter'', ''Guess#1'', ''$1'')') ->> 'code')"; }
race "two guesses at one username from two addresses on the shop's network: one answered, one slowed" \
  "$(GUESS 10.30.1.1)" "$(GUESS 10.30.1.2)" \
  "SELECT count(*) = 20 FROM public.login_attempt WHERE organization_slug = 'atk-rest' AND username = 'waiter'"

echo "Concurrency: $n races, $fail failed."
[[ $fail -eq 0 ]]

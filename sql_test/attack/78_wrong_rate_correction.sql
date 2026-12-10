-- sql_test/attack/78_wrong_rate_correction.sql — WRONG RATE CORRECTION RULE (0274): a payment saved while the owner's rate
-- was mistyped is counted again at today's rate (correct_transaction p_revalue), with 'corrections', the permission of
-- correcting a bill and writing off. Each "fails before" line names what the old code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a new takeaway bill with one 15,000 dish
CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;
-- the bill's live payment row in dollars (not cancelled, not a cancellation, not change)
CREATE FUNCTION pg_temp.usd_payment(p_bill bigint) RETURNS bigint LANGUAGE sql AS
  $$ SELECT max(t.id) FROM public.reservation_transaction t WHERE t.id_business = 901 AND t.id_reservation = p_bill AND t.type = 'payment'
       AND t.id_currency = 5001 AND t.id_reversed_transaction IS NULL
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = 901 AND x.id_reversed_transaction = t.id) $$;
CREATE FUNCTION pg_temp.sum_of(p_bill bigint, p_type text) RETURNS numeric LANGUAGE sql AS
  $$ SELECT COALESCE(sum(amount_in_base_currency), 0) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND type::text = p_type $$;

-- ── WR01: the dollar typed 13,100 instead of 1,310; $1.15 by card closes a 15,000 bill ───────────────────────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'WR01 setup: the dollar mistyped as 13,100');
SELECT pg_temp.bill() AS w1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 1.15, 5001, 'card')$$, :w1),
  'WR01 setup: $1.15 by card closes the 15,000 bill (counted 15,000)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'WR01 setup: the rate is fixed to 1,310');
SELECT pg_temp.usd_payment(:w1) AS p1 \gset

-- refused: as before without the choice, without 'corrections', on base money, and a direct write
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was wrong')$$, :p1),
  'INVALID_VALUE', 'WR01: without the choice, the same amount is still "nothing to correct" (CORRECTION RATE RULE stays)');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was wrong', NULL, true)$$, :p1),
  'NO_PERMISSION', 'WR01: a login without corrections cannot count it again');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, '', NULL, true)$$, :p1),
  'NOTE_REQUIRED', 'WR01: it needs a note saying why');

-- allowed: the staff member with corrections (not only the owner) counts it at today's rate; the gap is written off
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 13,100 by mistake', NULL, true)$$, :p1),
  'WR01: corrections counts $1.15 again at today''s rate (fails before: no such input)');
SELECT is((SELECT exchange_rate FROM public.reservation_transaction WHERE id_business = 901 AND id = pg_temp.usd_payment(:w1)), 1310::numeric,
  'WR01: the copy has today''s rate');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id = pg_temp.usd_payment(:w1)), 1506.5::numeric,
  'WR01: $1.15 is worth 1,506.5');
SELECT is(pg_temp.sum_of(:w1, 'write_off'), 13493.5::numeric, 'WR01: the 13,493.5 that never came in is written off, so the reports show it');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :w1), 15000::numeric, 'WR01: the bill still balances');
SELECT is((SELECT (details ->> 'todays_rate')::boolean FROM public.log WHERE id_business = 901 AND table_name = 'reservation_transaction' AND record_id = :p1
            ORDER BY id DESC LIMIT 1), true, 'WR01: the change history says it was counted at today''s rate');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'again', NULL, true)$$, pg_temp.usd_payment(:w1)),
  'INVALID_VALUE', 'WR01: the copy already has today''s rate: nothing to correct');

-- a base-currency payment has no rate to count again
SELECT pg_temp.bill() AS w2 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :w2), 'WR01 setup: 15,000 IQD cash');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate', NULL, true)$$,
  (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :w2 AND type = 'payment')),
  'INVALID_VALUE', 'WR01: base money has no rate to count again');
-- a write-off is not money that moves: nothing to count again
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate', NULL, true)$$,
  (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :w1 AND type = 'write_off')),
  'INVALID_VALUE', 'WR01: a write-off cannot be counted again');

-- ── WR02: the dollar typed 131 instead of 1,310: the payment was worth more; the extra goes back the way it was paid ──
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'WR02 setup: the dollar mistyped as 131');
SELECT pg_temp.bill() AS w3 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 114.51, 5001, 'card')$$, :w3),
  'WR02 setup: $114.51 by card closes the 15,000 bill (counted 15,000)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'WR02 setup: the rate is fixed');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true)$$, pg_temp.usd_payment(:w3)),
  'WR02: counted again at 1,310');
SELECT is(pg_temp.sum_of(:w3, 'refund'), -135008.1::numeric, 'WR02: 150,008.1 − 15,000 goes back');
SELECT is((SELECT payment_method::text FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :w3 AND type = 'refund'),
  'card', 'WR02: back the way it was paid, by card');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :w3), 15000::numeric, 'WR02: the bill balances');

-- ── WR03: $2 cash at 13,100 gave 11,200 IQD change; the change is cash already given out ─────────────────────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'WR03 setup: mistyped again');
SELECT pg_temp.bill() AS w4 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 2, 5001, 'cash', 11200, 5000)$$, :w4),
  'WR03 setup: $2 cash with 11,200 IQD change');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'WR03 setup: fixed');
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS iqd_before \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 13,100', NULL, true)$$, pg_temp.usd_payment(:w4)),
  'WR03: counted again although the change is now worth more than the $2 (the worth check is for new change only)');
SELECT is(pg_temp.sum_of(:w4, 'write_off'), 23580::numeric, 'WR03: 15,000 of food and 8,580 of cash given out are written off');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :iqd_before::numeric,
  'WR03: the 11,200 IQD stays out of the drawer: it really left');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :w4), 15000::numeric, 'WR03: the bill balances');

-- ── WR04: attacks ─────────────────────────────────────────────────────────────────────────────────────────────────────
-- the setting cannot be switched on from outside: a login that sets it and fixes only an amount still keeps the row's rate
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'WR04 setup: mistyped');
SELECT pg_temp.bill() AS w5 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, 5001, 'card')$$, :w5), 'WR04 setup: $1 on an open bill (13,100)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'WR04 setup: fixed');
SELECT atk.allowed(atk.owner(901), format($$SELECT pg_catalog.set_config('app.correction_todays_rate', 'on', false), public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 1.01, NULL, 'typo')$$,
  pg_temp.usd_payment(:w5)), 'WR04: an amount fixed with the setting switched on by hand');
SELECT is((SELECT exchange_rate FROM public.reservation_transaction WHERE id_business = 901 AND id = pg_temp.usd_payment(:w5)), 13100::numeric,
  'WR04: the setting from outside is ignored: the row keeps its own rate (CORRECTION RATE RULE)');
SELECT set_config('app.correction_todays_rate', '', false);
-- with the setting on, a new change row (not a copy) is still checked for its worth
SELECT pg_temp.bill() AS w6 \gset
SELECT atk.refused(atk.owner(901), format($$SELECT pg_catalog.set_config('app.correction_todays_rate', 'on', false), public.record_payment(gen_random_uuid(), %s, 1, 5001, 'cash', 100000, 5000)$$, :w6),
  'INVALID_VALUE', 'WR04: $1 with 100,000 IQD change is refused even with the setting on');
SELECT set_config('app.correction_todays_rate', '', false);
-- another business's row is not found
SELECT atk.refused(atk.owner(902), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'x', NULL, true)$$, pg_temp.usd_payment(:w4)),
  'NOT_FOUND', 'WR04: another business cannot reach the row');
-- a retry with the same key gives the same answer and saves nothing twice
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'WR04 setup: mistyped');
SELECT pg_temp.bill() AS w7 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 1.15, 5001, 'card')$$, :w7), 'WR04 setup: $1.15 by card');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'WR04 setup: fixed');
SELECT gen_random_uuid() AS k \gset
SELECT pg_temp.usd_payment(:w7) AS p7 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(%L, %s, NULL, NULL, NULL, NULL, NULL, 'rate', NULL, true)$$, :'k', :p7), 'WR04: first try');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(%L, %s, NULL, NULL, NULL, NULL, NULL, 'rate', NULL, true)$$, :'k', :p7), 'WR04: "Try again" with the same key');
SELECT is(pg_temp.sum_of(:w7, 'write_off'), 13493.5::numeric, 'WR04: written off once');

SELECT * FROM finish();
ROLLBACK;

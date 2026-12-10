-- sql_test/attack/80_refund_currency.sql — REFUND CURRENCY RULE (0276): money handed back to a customer is saved in the
-- currency staff chose (refund_bill, return_items, correct_transaction, close_bill: p_refund_id_currency), worth at least
-- what goes back in steps of 0.01, the bill counting exactly what goes back. Each "fails before" line names what the old
-- code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a takeaway bill with n dishes of 15,000
CREATE FUNCTION pg_temp.bill(n int DEFAULT 1) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":%s}]'')', v, n));
  RETURN v;
END $$;
-- a bill of n dishes paid in dinars cash and closed
CREATE FUNCTION pg_temp.closed(n int DEFAULT 1) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint := pg_temp.bill(n);
BEGIN
  PERFORM atk.val(atk.staff(901, 5003), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$q$, v, 15000 * n));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.back(p_bill bigint) RETURNS TABLE (cur bigint, method text, amount numeric, base numeric) LANGUAGE sql AS
  $$ SELECT id_currency, payment_method::text, trim_scale(amount), trim_scale(amount_in_base_currency) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND type = 'refund' AND NOT is_change ORDER BY id DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.drawer(p_cur bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur $$;
CREATE FUNCTION pg_temp.paid(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;

SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)', 'RC setup: $100 in the dollar drawer');

-- ── RC01: a complaint on a 15,000 bill paid in dinars; 5,000 back in dollars cash ─────────────────────────────────
SELECT pg_temp.closed() AS b1 \gset
SELECT pg_temp.drawer(5000) AS iqd1 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold', NULL, 5001)$$, :b1)) AS r1 \gset
SELECT is((SELECT row(cur, method, amount)::text FROM pg_temp.back(:b1)), row(5001::bigint, 'cash', -3.82::numeric)::text,
  'RC01: $3.82 cash back, in dollars (fails before: no such input; 5,000 IQD)');
SELECT is((SELECT base FROM pg_temp.back(:b1)), -5000::numeric, 'RC01: the bill counts exactly 5,000 ($3.82 is 5,004.2)');
SELECT is(pg_temp.paid(:b1), 10000::numeric, 'RC01: the bill ends paid 10,000, balanced');
SELECT is(pg_temp.drawer(5001), 96.18::numeric, 'RC01: $3.82 left the dollar drawer');
SELECT is(pg_temp.drawer(5000), :iqd1::numeric, 'RC01: the dinar drawer is untouched (fails before: 5,000 less)');
SELECT is(:'r1'::jsonb -> 'money_back' -> 'refund_money', '{"amount": 3.82, "id_currency": 5001}'::jsonb,
  'RC01: the answer says what to hand over');

-- ── RC02: an app one version back sends no currency: dinars, as before ──────────────────────────────────────────
SELECT pg_temp.closed() AS b2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold')$$, :b2),
  'RC02: refund_bill without the currency');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.back(:b2)), row(5000::bigint, -5000::numeric, -5000::numeric)::text,
  'RC02: 5,000 IQD back, the old behaviour');

-- ── RC03: refused, nothing saved ─────────────────────────────────────────────────────────────────────────────────
SELECT pg_temp.closed() AS b3 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold', NULL, 999999)$$, :b3),
  'NOT_FOUND', 'RC03: a currency that does not exist');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold', NULL, 5001)$$, :b3),
  'NO_PERMISSION', 'RC03: a login without corrections');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), -96.18, 5001)', 'RC03 setup: the dollar drawer emptied');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold', NULL, 5001)$$, :b3),
  'INSUFFICIENT_FUNDS', 'RC03: cash in dollars only while the dollar drawer holds it');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'card', 'cold', NULL, 5001)$$, :b3),
  'RC03: by card in dollars needs no cash');
SELECT is((SELECT row(cur, method, amount, base)::text FROM pg_temp.back(:b3)), row(5001::bigint, 'card', -3.82::numeric, -5000::numeric)::text,
  'RC03: $3.82 back on the card');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)', 'RC03: $100 back in the dollar drawer');

-- ── RC04: items back in dollars ─────────────────────────────────────────────────────────────────────────────────
SELECT pg_temp.closed(2) AS b4 \gset
SELECT max(id) AS l4 FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :b4 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s, '[{"id_reservation_order":%s,"quantity":1}]', true, 'cash', 'wrong dish', NULL, 5001)$$, :b4, :l4),
  'RC04: one dish of two back, the money in dollars');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.back(:b4)), row(5001::bigint, -11.46::numeric, -15000::numeric)::text,
  'RC04: $11.46 back (15,000 ÷ 1,310 = 11.4504, never less), the bill counts 15,000 (fails before: 15,000 IQD)');
SELECT is(pg_temp.paid(:b4), 15000::numeric, 'RC04: the bill ends paid 15,000, balanced');

-- ── RC05: closing a bill paid above its total gives the extra back in dollars ──────────────────────────────────
SELECT pg_temp.bill(2) AS b5 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 30000, 5000, 'cash')$$, :b5), 'RC05 setup: 30,000 paid');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_discount(%s, NULL, 'amount', 15000)$$, :b5), 'RC05 setup: 15,000 off after paying');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash', p_refund_id_currency => 5001)$$, :b5),
  'RC05: closes, the extra back in dollars');
SELECT is((SELECT row(cur, method, amount, base)::text FROM pg_temp.back(:b5)), row(5001::bigint, 'cash', -11.46::numeric, -15000::numeric)::text,
  'RC05: $11.46 cash back, the bill counts 15,000 (fails before: 15,000 IQD)');
SELECT is((SELECT row(trim_scale(paid), trim_scale(final_total), is_discharged)::text FROM public.reservation WHERE id_business = 901 AND id = :b5),
  row(15000::numeric, 15000::numeric, true)::text, 'RC05: closed balanced');

-- ── RC06: a payment fixed upward on a closed bill: the extra back in dollars ────────────────────────────────────
SELECT pg_temp.closed() AS b6 \gset
SELECT max(id) AS p6 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6 AND type = 'payment' \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 20000, 'cash', 'was 20,000', NULL, false, 5001)$$, :p6),
  'RC06: 15,000 fixed to 20,000, the 5,000 extra back in dollars');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.back(:b6)), row(5001::bigint, -3.82::numeric, -5000::numeric)::text,
  'RC06: $3.82 back, counted 5,000');
SELECT is(pg_temp.paid(:b6), 15000::numeric, 'RC06: the bill stays paid 15,000');

-- ── RC07: "Try again" with the same key hands it over once ──────────────────────────────────────────────────────
SELECT pg_temp.closed() AS b7 \gset
SELECT gen_random_uuid() AS k7 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(%L, %s, 5000, 'cash', 'cold', NULL, 5001)$$, :'k7', :b7), 'RC07: first try');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(%L, %s, 5000, 'cash', 'cold', NULL, 5001)$$, :'k7', :b7), 'RC07: the same key again');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b7 AND type = 'refund'), 1::bigint,
  'RC07: one refund row');

-- ── RC08: the exact count is only for the one row fn_refund_money saves ──────────────────────────────────────────
SELECT pg_temp.closed() AS b8 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'card', 'cold', NULL, 5001)$$, :b8), 'RC08 setup: $3.82 by card');
SELECT max(id) AS rr8 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b8 AND type = 'refund' \gset
DO $$ BEGIN PERFORM set_config('app.refund_base', '4999', true); END $$;
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, -3.81, 'card', 'was 3.81')$$, :rr8),
  'RC08: the refund fixed to $3.81 with app.refund_base set by hand');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b8 AND type = 'refund'
            AND id_corrected_transaction = :rr8), -4991.1::numeric, 'RC08: the copy counts its own value, not the setting');

SELECT * FROM finish();
ROLLBACK;

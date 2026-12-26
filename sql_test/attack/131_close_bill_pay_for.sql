-- sql_test/attack/131_close_bill_pay_for.sql — close_bill p_pay_for (0412): closing with a payment says what it pays for
-- (p_pay_for, handed to fn_take_payment), so if another tablet paid part meanwhile, close_bill refuses with BILL_CHANGED and
-- saves nothing instead of turning the extra into a tip. Fails before 0412: close_bill had no p_pay_for, so 45,000 with
-- keep_change on a bill that dropped from 45,000 to 30,000 paid 30,000, put 15,000 into staff tips and closed the bill.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; customer 5000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill3() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":3}]'')', v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.tips901() RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(tips) FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 $$;
CREATE FUNCTION pg_temp.left_(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(final_total - paid) FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;
CREATE FUNCTION pg_temp.closed(p_bill bigint) RETURNS boolean LANGUAGE sql AS
  $$ SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;

SELECT pg_temp.tips901() AS tips0 \gset

-- ── CP01: 45,000 bill; another tablet pays 15,000 (30,000 left); stale close with p_pay_for = 45,000 is refused ───────
SELECT pg_temp.bill3() AS b1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash', p_pay_for => 45000)$$, :b1),
  'CP01 setup: tablet 1 pays 15,000 on 45,000 bill (30,000 left)');
-- keep the change (the dangerous case: before 0412, 15,000 went silently to staff tips and the bill closed)
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash',
  p_keep_change => true, p_pay_for => 45000)$$, :b1), 'BILL_CHANGED',
  'CP01: stale close with keep_change refused (fails before 0412: closed with 15,000 tip)');
-- keep the change with an extra tip typed above the old total too
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 50000, 5000, 'cash',
  p_keep_change => true, p_pay_for => 45000)$$, :b1), 'BILL_CHANGED',
  'CP01: stale close with 50,000 keep_change refused');
-- plain payment without keep_change
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash',
  p_pay_for => 45000)$$, :b1), 'BILL_CHANGED',
  'CP01: stale plain close refused with BILL_CHANGED');
SELECT is(pg_temp.closed(:b1), false, 'CP01: bill is still open');
SELECT is(pg_temp.left_(:b1), 30000::numeric, 'CP01: still 30,000 left, nothing saved');
SELECT is(pg_temp.tips901(), :tips0::numeric, 'CP01: no tip saved');
-- after refreshing, cashier closes for the true 30,000 left
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 30000, 5000, 'cash',
  p_pay_for => 30000)$$, :b1), 'CP01: refreshed close with p_pay_for = 30,000 succeeds');
SELECT is(pg_temp.closed(:b1), true, 'CP01: closed');
SELECT is(pg_temp.tips901(), :tips0::numeric, 'CP01: still no tip');

-- ── CP02: valid keep_change with exact p_pay_for closes and saves only the intended tip ───────────────────────────────
SELECT pg_temp.bill3() AS b2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 50000, 5000, 'cash',
  p_keep_change => true, p_pay_for => 45000)$$, :b2), 'CP02: 50,000 keep_change for exact 45,000 left');
SELECT is(pg_temp.closed(:b2), true, 'CP02: closed');
SELECT is(pg_temp.tips901() - :tips0::numeric, 5000::numeric, 'CP02: intended 5,000 tip saved');

-- ── CP03: another tablet adds a dish (left grows 45,000 -> 60,000); stale keep_change close is refused BILL_UNPAID ────
SELECT pg_temp.bill3() AS b3 \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b3),
  'CP03 setup: tablet 1 adds a 4th dish (60,000 total)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 70000, 5000, 'cash',
  p_keep_change => true, p_pay_for => 45000)$$, :b3), 'BILL_UNPAID',
  'CP03: stale p_pay_for < left refuses closing (rolls back payment and tip)');
SELECT is(pg_temp.closed(:b3), false, 'CP03: still open');
SELECT is(pg_temp.left_(:b3), 60000::numeric, 'CP03: nothing saved');

-- ── CP04: bill already fully paid (left = 0): payment gives BILL_ALREADY_PAID, NULL amount with p_pay_for BILL_CHANGED ─
SELECT pg_temp.bill3() AS b4 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 45000, 5000, 'cash')$$, :b4),
  'CP04 setup: tablet 1 pays the whole 45,000');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash',
  p_keep_change => true, p_pay_for => 45000)$$, :b4), 'BILL_ALREADY_PAID',
  'CP04: fully paid bill with money typed still answers BILL_ALREADY_PAID');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment',
  p_pay_for => 45000)$$, :b4), 'BILL_CHANGED',
  'CP04: fully paid bill with p_pay_for and no amount answers BILL_CHANGED');
SELECT is(pg_temp.closed(:b4), false, 'CP04: still open');

-- ── CP05: bad values, wrong ways, wrong business and missing permission: refused, nothing saved ───────────────────────
SELECT pg_temp.bill3() AS b5 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => 0)$$, :b5),
  'NEGATIVE_VALUE', 'CP05: p_pay_for = 0');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => -10)$$, :b5),
  'NEGATIVE_VALUE', 'CP05: negative p_pay_for');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => 45000.0001)$$, :b5),
  'AMOUNT_DECIMALS', 'CP05: p_pay_for with 4 decimals');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => 10000000000000000)$$, :b5),
  'NUMBER_TOO_BIG', 'CP05: p_pay_for above 10^15');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000, p_pay_for => 45000)$$, :b5),
  'INVALID_VALUE', 'CP05: p_pay_for with debt (MONEY ONLY WITH A PAYMENT)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'x', p_pay_for => 45000)$$, :b5),
  'INVALID_VALUE', 'CP05: p_pay_for with write_off');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debt_amount => 45000, p_id_business_customer => 5000, p_pay_for => 45000)$$, :b5),
  'INVALID_VALUE', 'CP05: p_pay_for with split');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_pay_for => 45000)$$, :b5),
  'INVALID_VALUE', 'CP05: p_pay_for with NULL settle way');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => 45000)$$, :b5),
  'NO_PERMISSION', 'CP05: no take_payment permission');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash', p_pay_for => 45000)$$, :b5),
  'NOT_FOUND', 'CP05: another business');
SELECT is(pg_temp.left_(:b5), 45000::numeric, 'CP05: nothing saved');

-- ── CP06: request key retry includes p_pay_for in its fingerprint ─────────────────────────────────────────────────────
SELECT gen_random_uuid() AS k6 \gset
SELECT pg_temp.bill3() AS b6 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(%L, %s, 'payment', 45000, 5000, 'cash', p_pay_for => 45000)$$, :'k6', :b6),
  'CP06: closed once');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(%L, %s, 'payment', 45000, 5000, 'cash', p_pay_for => 45000)$$, :'k6', :b6),
  'CP06: retry with same key and same p_pay_for returns first answer');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(%L, %s, 'payment', 45000, 5000, 'cash', p_pay_for => 40000)$$, :'k6', :b6),
  'REQUEST_KEY_REUSED', 'CP06: same key with different p_pay_for refused');

-- ── CP07: Going back: omitting p_pay_for (NULL) still closes normally ─────────────────────────────────────────────────
SELECT pg_temp.bill3() AS b7 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 45000, 5000, 'cash')$$, :b7),
  'CP07: old app omitting p_pay_for still closes');
SELECT is(pg_temp.closed(:b7), true, 'CP07: closed');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/84_share_with_change_back.sql — a share paid with all the change back (0281): in the Bill page's Close
-- window, the part of the bill a payment settles while the rest goes on a tab or is written off. fn_take_payment takes what
-- the money pays for (p_pay_for) also without keep the change, and counts change in another currency against that share
-- (CHANGE CURRENCY RULE), so the debt or write-off typed still closes the bill. Each "fails before" line names what the old
-- code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; customer 5000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a takeaway bill of two 15,000 dishes (30,000)
CREATE FUNCTION pg_temp.bill2() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":2}]'')', v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.left_(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(final_total - paid) FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;
CREATE FUNCTION pg_temp.closed(p_bill bigint) RETURNS boolean LANGUAGE sql AS
  $$ SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;
CREATE FUNCTION pg_temp.rows(p_bill bigint) RETURNS bigint LANGUAGE sql AS
  $$ SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = p_bill $$;

SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)', 'SC setup: $100 in the dollar drawer');

-- ── SC01: 15,000 on Ahmed's tab; Sara pays her 15,000 share with 20,000 IQD, $3.82 back: the bill closes ─────────────
SELECT pg_temp.bill2() AS s1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 15000)$$, :s1), 'SC01: 20,000 IQD for a 15,000 share, all back as $3.82 (fails before: INVALID_VALUE)');
SELECT is((SELECT trim_scale(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :s1 AND is_change),
  -5000::numeric, 'SC01: the change counts exactly the 5,000 over the share');
SELECT is(pg_temp.left_(:s1), 15000::numeric, 'SC01: 15,000 left for the tab (before: 15,004.2)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split',
  p_debts => '[{"id_business_customer":5000,"amount":15000}]')$$, :s1), 'SC01: 15,000 on Ahmed closes the bill (before: BILL_UNPAID)');
SELECT is(pg_temp.closed(:s1), true, 'SC01: closed');

-- ── SC02: the same share paid with $20 and $8.54 back (one net $11.46 row): capped at the share ─────────────────────
SELECT pg_temp.bill2() AS s2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 8.54, 5001,
  p_pay_for => 15000)$$, :s2), 'SC02: $20 for a 15,000 share, $8.54 back');
SELECT is(pg_temp.left_(:s2), 15000::numeric, 'SC02: 15,000 left for the tab (before: 14,987.4)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split',
  p_debts => '[{"id_business_customer":5000,"amount":15000}]')$$, :s2), 'SC02: 15,000 on Ahmed closes the bill');

-- ── SC03: a 15,000 write-off instead of the tab (the app sends 'split' with the write-off and no tab) ───────────────
SELECT pg_temp.bill2() AS s3 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 15000)$$, :s3), 'SC03: 20,000 IQD for a 15,000 share, $3.82 back');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_write_off_amount => 15000, p_debt_amount => 0,
  p_note => 'birthday')$$, :s3), 'SC03: the 15,000 write-off closes the bill (before: BILL_UNPAID)');

-- ── SC04: a share paid exactly, with no change, still settles only the share ────────────────────────────────────────
SELECT pg_temp.bill2() AS s4 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash', p_pay_for => 15000)$$, :s4),
  'SC04: 15,000 IQD for a 15,000 share');
SELECT is(pg_temp.left_(:s4), 15000::numeric, 'SC04: 15,000 left');

-- ── SC05: refused, nothing saved ────────────────────────────────────────────────────────────────────────────────────
SELECT pg_temp.bill2() AS s5 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 40000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 35000)$$, :s5), 'BILL_CHANGED', 'SC05: a share bigger than what is left (another tablet paid meanwhile)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 0)$$, :s5), 'NEGATIVE_VALUE', 'SC05: a share of 0');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'card', 3.82, 5001,
  p_pay_for => 15000)$$, :s5), 'CHANGE_NEEDS_CASH', 'SC05: dollar change for a card payment');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 15000)$$, :s5), 'NO_PERMISSION', 'SC05: a login without take_payment');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001,
  p_pay_for => 15000)$$, :s5), 'NOT_FOUND', 'SC05: another business''s staff on this bill');
SELECT is(pg_temp.rows(:s5), 0::bigint, 'SC05: nothing saved');
-- a retry with the same key returns the first answer, never a second payment
SELECT gen_random_uuid() AS k6 \gset
SELECT pg_temp.bill2() AS s6 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 20000, 5000, 'cash', 3.82, 5001, p_pay_for => 15000)$$, :'k6', :s6),
  'SC05: paid once');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 20000, 5000, 'cash', 3.82, 5001, p_pay_for => 15000)$$, :'k6', :s6),
  'SC05: Try again with the same key');
SELECT is(pg_temp.left_(:s6), 15000::numeric, 'SC05: still paid only once');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 20000, 5000, 'cash', 3.82, 5001, p_pay_for => 14000)$$, :'k6', :s6),
  'REQUEST_KEY_REUSED', 'SC05: the same key with another share');

SELECT is(atk.drift(), '', 'SC: every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

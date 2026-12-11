-- sql_test/attack/82_debt_change_currency.sql — CHANGE CURRENCY RULE for debt payments (0278): a debt payment's change in
-- another currency counts exactly what the debt got above what was owed, when within one cent of it (record_debt_payment
-- sets app.change_base), and the debt payment row takes off the same (app.payment_change_base, 0280), so the cached debt
-- agrees. Each "fails before" line names what the old code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; customer 5000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a bill of one 15,000 dish closed on customer 5000's tab
CREATE FUNCTION pg_temp.debt() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  PERFORM atk.val(atk.owner(901), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$q$, v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.owed(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(public.fn_bill_open_debt(901, p_bill, 5000)) $$;
CREATE FUNCTION pg_temp.change(p_bill bigint) RETURNS TABLE (cur bigint, amount numeric, base numeric) LANGUAGE sql AS
  $$ SELECT id_currency, trim_scale(amount), trim_scale(amount_in_base_currency) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND is_change ORDER BY id DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.drawer(p_cur bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur $$;

SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)', 'DC setup: $100 in the dollar drawer');

-- ── DC01: 20,000 IQD on a 15,000 debt, $3.82 back (worth 5,004.2) counts 5,000: the debt is paid ──────────────────
SELECT pg_temp.debt() AS d1 \gset
SELECT is(pg_temp.owed(:d1), 15000::numeric, 'DC01: 15,000 owed');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.82, 5001)$$, :d1),
  'DC01: 20,000 IQD cash, $3.82 back');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.change(:d1)), row(5001::bigint, -3.82::numeric, -5000::numeric)::text,
  'DC01: the change counts exactly 5,000 (fails before: -5,004.2)');
SELECT is(pg_temp.owed(:d1), 0::numeric, 'DC01: nothing left owed (fails before: 4.2)');
SELECT is(pg_temp.drawer(5001), 96.18::numeric, 'DC01: $3.82 left the dollar drawer');
SELECT is(current_setting('app.change_base', true), '', 'DC01: the setting is cleared after the change row');
SELECT is((SELECT trim_scale(debt) FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric,
  'DC01: the Customers page shows nothing owed (0280; fails before: 4.2)');
SELECT is(atk.drift(), '', 'DC01: every cache still matches its rows (0280; fails before: 901:customer:5000)');

-- ── DC02: dollars in, dollar change: one row of what stays, the cap makes it exact ────────────────────────────────
SELECT pg_temp.debt() AS d2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', NULL, 8.54, 5001)$$, :d2),
  'DC02: $20 cash, $8.54 back');
SELECT is(pg_temp.owed(:d2), 0::numeric, 'DC02: nothing left owed');
SELECT is(atk.drift(), '', 'DC02: every cache still matches its rows');

-- ── DC05 (0280): $3.81 back (4,991.1, within one cent of the 5,000 extra) is taken, counted 5,000, nothing owed ────
SELECT pg_temp.debt() AS d5 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.81, 5001)$$, :d5),
  'DC05: 20,000 IQD cash, $3.81 back (fails before: DEBT_OVERPAY)');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.change(:d5)), row(5001::bigint, -3.81::numeric, -5000::numeric)::text,
  'DC05: the change counts exactly 5,000');
SELECT is(pg_temp.owed(:d5), 0::numeric, 'DC05: nothing left owed');
SELECT is(atk.drift(), '', 'DC05: every cache still matches its rows');
SELECT is(current_setting('app.payment_change_base', true), '', 'DC05: the setting is cleared after the payment row');
-- one cent further is not "within one cent": $3.80 (4,978) leaves 22 of the extra as a tip, and a debt payment has none
SELECT pg_temp.debt() AS d6 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.80, 5001)$$, :d6),
  'DEBT_OVERPAY', 'DC05: $3.80 back is 22 short of the extra');
SELECT is(pg_temp.owed(:d6), 15000::numeric, 'DC05: still 15,000 owed, nothing saved');

-- ── DC03: a debt payment has no tip: change worth less than the extra is refused, nothing saved ───────────────────
SELECT pg_temp.debt() AS d3 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 18000, 5000, 'cash', NULL, 2, 5001)$$, :d3),
  'DEBT_OVERPAY', 'DC03: 18,000 IQD with only $2 back (2,620 of the 3,000 extra)');
SELECT is(pg_temp.owed(:d3), 15000::numeric, 'DC03: still 15,000 owed');

-- ── DC04: refused, nothing saved ──────────────────────────────────────────────────────────────────────────────────
SELECT pg_temp.debt() AS d4 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'card', NULL, 3.82, 5001)$$, :d4),
  'CHANGE_NEEDS_CASH', 'DC04: dollar change for a card payment');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.82, 999999)$$, :d4),
  'NOT_FOUND', 'DC04: change in a currency that does not exist');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.82, 5001)$$, :d4),
  'NO_PERMISSION', 'DC04: a login without take_payment');
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, 5001)', -pg_temp.drawer(5001)), 'DC04: the dollar drawer emptied');
SELECT is(pg_temp.drawer(5001), 0::numeric, 'DC04: no dollars left');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 3.82, 5001)$$, :d4),
  'INSUFFICIENT_FUNDS', 'DC04: dollar change with an empty dollar drawer');
SELECT is(pg_temp.owed(:d4), 15000::numeric, 'DC04: still 15,000 owed, nothing saved');

SELECT * FROM finish();
ROLLBACK;

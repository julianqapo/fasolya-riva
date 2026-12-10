-- sql_test/attack/81_change_currency.sql — CHANGE CURRENCY RULE (0277): change given back in another currency with all the
-- extra going back counts exactly what the bill got above what was left, when its amount is within one cent of it
-- (fn_take_payment sets app.change_base, fill_base reads it). Each "fails before" line names what the old code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a takeaway bill with one dish of 15,000
CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.change(p_bill bigint) RETURNS TABLE (cur bigint, amount numeric, base numeric) LANGUAGE sql AS
  $$ SELECT id_currency, trim_scale(amount), trim_scale(amount_in_base_currency) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND is_change ORDER BY id DESC LIMIT 1 $$;
CREATE FUNCTION pg_temp.paid(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = p_bill $$;
CREATE FUNCTION pg_temp.drawer(p_cur bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur $$;
CREATE FUNCTION pg_temp.rows(p_bill bigint) RETURNS bigint LANGUAGE sql AS
  $$ SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = p_bill $$;

-- ── CC01: no dollars in the drawer: dollar change is refused, nothing saved ────────────────────────────────────────
SELECT pg_temp.bill() AS b0 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001)$$, :b0),
  'INSUFFICIENT_FUNDS', 'CC01: dollar change with an empty dollar drawer');
SELECT is(pg_temp.rows(:b0), 0::bigint, 'CC01: nothing saved');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)', 'CC setup: $100 in the dollar drawer');

-- ── CC02: 20,000 IQD on 15,000, all back in dollars: $3.82 (worth 5,004.2) counts 5,000 ────────────────────────────
SELECT pg_temp.bill() AS b1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001)$$, :b1),
  'CC02: 20,000 IQD cash, $3.82 back');
SELECT is((SELECT row(cur, amount, base)::text FROM pg_temp.change(:b1)), row(5001::bigint, -3.82::numeric, -5000::numeric)::text,
  'CC02: the change counts exactly 5,000 (fails before: -5,004.2)');
SELECT is(pg_temp.paid(:b1), 15000::numeric, 'CC02: the bill is paid exactly 15,000 (fails before: 14,995.8)');
SELECT is(pg_temp.drawer(5001), 96.18::numeric, 'CC02: $3.82 left the dollar drawer');
SELECT is(current_setting('app.change_base', true), '', 'CC02: the setting is cleared after the change row');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s)$$, :b1),
  'CC02: the bill closes with nothing left (fails before: BILL_UNPAID, 4.2 short)');

-- ── CC03: the same inside close_bill's payment ───────────────────────────────────────────────────────────────────
SELECT pg_temp.bill() AS b2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20000, 5000, 'cash', 3.82, 5001)$$, :b2),
  'CC03: close_bill with 20,000 IQD and $3.82 back');
SELECT is(pg_temp.paid(:b2), 15000::numeric, 'CC03: closed paid exactly 15,000 (fails before: BILL_UNPAID)');

-- ── CC04: a cent less ($3.81, worth 4,991.1) is within one cent too: still exactly 5,000 ──────────────────────────
SELECT pg_temp.bill() AS b3 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.81, 5001)$$, :b3),
  'CC04: $3.81 back');
SELECT is(pg_temp.paid(:b3), 15000::numeric, 'CC04: paid exactly 15,000 (fails before: 15,008.9)');

-- ── CC05: change well under the extra is counted at its own value, never stretched ────────────────────────────────
SELECT pg_temp.bill() AS b4 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3, 5001)$$, :b4),
  'CC05: $3 back on a 5,000 extra');
SELECT is((SELECT base FROM pg_temp.change(:b4)), -3930::numeric, 'CC05: $3 counts 3,930');
SELECT is(pg_temp.paid(:b4), 16070::numeric, 'CC05: the bill is paid 16,070, the rest still to settle');

-- ── CC06: part back with keep the change: the payment covers the bill plus the change, the rest is the tip ─────────
SELECT pg_temp.bill() AS b5 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 2, 5001, 0, true)$$, :b5),
  'CC06: $2 back, keep the rest');
SELECT is((SELECT base FROM pg_temp.change(:b5)), -2620::numeric, 'CC06: $2 counts 2,620, its own value');
SELECT is(pg_temp.paid(:b5), 15000::numeric, 'CC06: paid exactly 15,000');
SELECT is((SELECT trim_scale(amount) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b5 AND type = 'tip'),
  2380::numeric, 'CC06: 2,380 is the tip');

-- ── CC07: dollars in, dinar change: nothing to round ──────────────────────────────────────────────────────────────
SELECT pg_temp.bill() AS b6 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 11200, 5000)$$, :b6),
  'CC07: $20 cash, 11,200 IQD back');
SELECT is(pg_temp.paid(:b6), 15000::numeric, 'CC07: paid exactly 15,000');

-- ── CC08: refused, nothing saved ──────────────────────────────────────────────────────────────────────────────────
SELECT pg_temp.bill() AS b7 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'card', 3.82, 5001)$$, :b7),
  'CHANGE_NEEDS_CASH', 'CC08: dollar change for a card payment');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 16, 5001)$$, :b7),
  'INVALID_VALUE', 'CC08: change worth more than the money handed over ($16 is 20,960)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 999999)$$, :b7),
  'NOT_FOUND', 'CC08: change in a currency that does not exist');
SELECT is(pg_temp.rows(:b7), 0::bigint, 'CC08: nothing saved');

-- ── CC09: cancelling the payment takes the change back with it, exactly ──────────────────────────────────────────
SELECT pg_temp.bill() AS b8 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001)$$, :b8)) ->> 'payment' AS p8 \gset
SELECT pg_temp.drawer(5001) AS usd8 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'typed on the wrong bill', gen_random_uuid())$$, :p8),
  'CC09: the payment is cancelled');
SELECT is(pg_temp.paid(:b8), 0::numeric, 'CC09: the bill is back to 0 paid');
SELECT is(pg_temp.drawer(5001), :usd8::numeric + 3.82, 'CC09: the $3.82 is back in the dollar drawer');

-- ── CC10: a corrected payment keeps its change counted exactly ────────────────────────────────────────────────────
SELECT pg_temp.bill() AS b9 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 3.82, 5001)$$, :b9)) ->> 'payment' AS p9 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, 5000, 21000, NULL, 'typed 20,000, it was 21,000')$$, :p9),
  'CC10: 20,000 corrected to 21,000');
SELECT is((SELECT base FROM pg_temp.change(:b9)), -5000::numeric, 'CC10: the change copy still counts 5,000');
SELECT is(pg_temp.paid(:b9), 16000::numeric, 'CC10: the bill is paid 16,000 (21,000 less the 5,000 back)');

SELECT * FROM finish();
ROLLBACK;

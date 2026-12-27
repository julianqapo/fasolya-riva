-- sql_test/attack/132_refund_cap_debt_payment.sql — trg_reservation_transaction_refund_cap (0414): cancelling or lowering
-- a debt_payment (or lowering a payment) after that money was already refunded is refused with REFUND_MORE_THAN_PAID, so
-- net money on a bill never drops below 0. Valid corrections that keep net money >= 0 (e.g. fixing a debt_payment's method
-- without lowering it) and cancelling a debt_payment with change when no refund happened still work.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; customer 5000 'Ahmed'; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;

CREATE FUNCTION pg_temp.net_in(p_bill bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT COALESCE(sum(amount_in_base_currency), 0) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND type IN ('payment', 'refund', 'debt_payment') $$;

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;

-- seed cash floats so cash refunds and foreign-currency change never hit INSUFFICIENT_FUNDS
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)$$);

-- ── RC01: 15,000 on debt -> +5,000 debt_payment -> full refund (-5,000 cash) -> cancel/lower debt_payment refused ────
SELECT pg_temp.bill() AS b1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :b1),
  'RC01 setup: 15,000 bill closed on Ahmed''s debt');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 5000, 5000, 'card')$$, :b1)) ->> 'id')::bigint AS dp1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 15000, 'cash', 'returned')$$, :b1),
  'RC01 setup: full refund cancels 10,000 debt and refunds 5,000 cash');
SELECT is(pg_temp.net_in(:b1), 0::numeric, 'RC01 setup: net money on bill is 0');

-- cancelling the refunded debt_payment is refused (fails before 0414: left net_in = -5,000 and Ahmed owing 5,000)
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'mistake', gen_random_uuid())$$, :dp1),
  'REFUND_MORE_THAN_PAID', 'RC01: cancelling refunded debt_payment refused');
-- cannot be bypassed by setting app.correction_todays_rate from outside
SELECT atk.refused(atk.owner(901), format($$SELECT pg_catalog.set_config('app.correction_todays_rate', 'on', false), public.cancel_transaction(%s, 'bypass', gen_random_uuid())$$, :dp1),
  'REFUND_MORE_THAN_PAID', 'RC01: cannot bypass cancel block with app.correction_todays_rate');
SELECT set_config('app.correction_todays_rate', '', false);
-- lowering the refunded debt_payment via correct_transaction is also refused
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 1000, NULL, 'lower')$$, :dp1),
  'REFUND_MORE_THAN_PAID', 'RC01: lowering refunded debt_payment refused');
-- direct reversal insert past every function is also refused
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    amount, amount_in_base_currency, id_reversed_transaction, note) VALUES (901, %s, 5000, 1, 'debt_payment', -5000, 0, %s, 'direct')$$, :b1, :dp1)),
  'REFUND_MORE_THAN_PAID', 'RC01: direct debt_payment reversal past every function refused');
SELECT is(pg_temp.net_in(:b1), 0::numeric, 'RC01: net money still 0 after all refusals');

-- valid correction that keeps the same amount (card -> cash) is still allowed because net money ends at 0
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, NULL, NULL, 'was cash')$$, :dp1),
  'RC01: fixing debt_payment method without lowering amount still succeeds');
SELECT is(pg_temp.net_in(:b1), 0::numeric, 'RC01: net money still 0 after method fix');

-- ── RC02: lowering a bill payment via correct_transaction after a refund is also refused ─────────────────────────────
SELECT pg_temp.bill() AS b2 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b2),
  'RC02 setup: 15,000 bill paid in cash');
SELECT max(id) AS p2 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b2 AND type = 'payment' \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 10000, 'cash', 'partial refund')$$, :b2),
  'RC02 setup: 10,000 cash refunded (net 5,000 left)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 4000, 'write_off', 'too low')$$, :p2),
  'REFUND_MORE_THAN_PAID', 'RC02: lowering payment below already-refunded amount refused');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 10000, 'write_off', 'exact floor')$$, :p2),
  'RC02: lowering payment to exact refunded amount (net 0) allowed');
SELECT is(pg_temp.net_in(:b2), 0::numeric, 'RC02: net money ends at 0');

-- ── RC03: cancelling a debt_payment that gave change in another currency still works when no refund happened ─────────
SELECT pg_temp.bill() AS b3 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :b3),
  'RC03 setup: 15,000 bill closed on Ahmed''s debt');
-- Ahmed hands $20 (26,200 IQD) and gets 11,200 IQD change (net 15,000)
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', 'usd with change', 11200, 5000)$$, :b3)) ->> 'id')::bigint AS dp3 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'wrong customer', gen_random_uuid())$$, :dp3),
  'RC03: cancelling debt_payment with change succeeds (deferred trigger sees both reversals)');
SELECT is(pg_temp.net_in(:b3), 0::numeric, 'RC03: net money back to 0');

-- ── RC04: WRONG RATE CORRECTION RULE when only the change row's rate was mistyped (base payment + foreign change) ───
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'RC04 setup: USD mistyped as 131');
SELECT pg_temp.bill() AS b4 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 20000, 5000, 'cash', 38.17, 5001)$$, :b4),
  'RC04 setup: 20,000 IQD cash with $38.17 change (counted 5,000 IQD at mistyped 131)');
SELECT max(id) AS p4 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b4 AND type = 'payment' \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'RC04 setup: USD fixed to 1,310');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true)$$, :p4),
  'RC04: revaluing base payment whose foreign change rate was mistyped succeeds (write-off covers the cash loss)');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b4), 15000::numeric, 'RC04: bill stays balanced');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/148_wrong_rate_debt_payment_and_refund_revalue.sql — 0437 (WRONG RATE CORRECTION RULE):
-- 1. correct_transaction(..., p_revalue => true) on a debt_payment saved at a mistyped rate:
--    - When today's rate makes it worth more than open debt (+ change), splits excess into 'overpayment' and
--      refunds it immediately (in p_refund_id_currency, defaulting to base) instead of failing with DEBT_OVERPAY.
--    - When today's rate makes cash change exceed the payment, writes off the cash-change loss as 'debt_write_off'
--      so business_customer.debt never rises above what was owed (or writes off the whole shortfall with 'write_off').
-- 2. fn_reservation_transaction_refund_cap allows same-amount foreign refund copies revalued at today's rate
--    when net money on the bill was >= 0 before active same-amount refund rate jumps, while still blocking any
--    extra refund, raised refund amount, or cancellation of the underlying payment.
-- Restaurant 901: base IQD 5000, USD 5001 (rate 1,310); dish 5001 at 15,000; customer 5000 'Ahmed';
-- staff 5002 'nobody', 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill(p_qty int DEFAULT 1) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":%s}]'')', v, p_qty));
  RETURN v;
END $$;

CREATE FUNCTION pg_temp.debt_bill(p_qty int DEFAULT 1) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint := pg_temp.bill(p_qty);
BEGIN
  PERFORM atk.val(atk.owner(901), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$q$, v));
  SET CONSTRAINTS ALL IMMEDIATE;
  SET CONSTRAINTS ALL DEFERRED;
  RETURN v;
END $$;

CREATE FUNCTION pg_temp.sum_of(p_bill bigint, p_type text) RETURNS numeric LANGUAGE sql AS
  $$ SELECT COALESCE(sum(amount_in_base_currency), 0) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND type::text = p_type $$;

CREATE FUNCTION pg_temp.open_debt(p_bill bigint, p_cust bigint DEFAULT 5000) RETURNS numeric LANGUAGE sql AS
  $$ SELECT public.fn_bill_open_debt(901, p_bill, p_cust) $$;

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

-- add a third currency (EUR, rate 1,450) and a second customer for cross-currency / cross-customer checks
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('EUR', '€')$$) ->> 'id')::bigint AS eur \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1450, 'base_per_unit')$$, :eur),
  '0437 setup: EUR rate 1,450');
SELECT (atk.val(atk.owner(901), $$SELECT public.find_or_create_business_customer('Omar')$$) ->> 'id')::bigint AS cust2 \gset

-- ── DR01: overpaid card debt_payment (rate 131 -> 1,310) splits excess into immediately refunded overpayment ─────────
SELECT pg_temp.debt_bill() AS b1a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$,
  'DR01 setup: USD mistyped as 131');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 114.51, 5001, 'card')$$, :b1a)) ->> 'id')::bigint AS dp1a \gset
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric,
  'DR01 setup: Ahmed debt is 0 at mistyped rate 131');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$,
  'DR01 setup: USD rate fixed to 1,310');

-- default base currency IQD refund (fails before 0437: DEBT_OVERPAY)
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true)$$, :dp1a)) AS r1a \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric,
  'DR01a: Ahmed debt stays 0');
SELECT is(pg_temp.sum_of(:b1a, 'overpayment'), 0::numeric,
  'DR01a: overpayment nets to 0 (immediately refunded)');
SELECT is(jsonb_array_length(atk.val(atk.staff(901, 5003), $$SELECT public.list_overpaid_bills()$$)), 0,
  'DR01a: bill does not appear as unreturned overpayment');
SELECT is(trim_scale((:'r1a'::jsonb -> 'settled' ->> 'refund')::numeric), 134995.5::numeric,
  'DR01a: settled.refund is 134,995.5 IQD ($103.05 at 1,310)');
SELECT is(trim_scale((:'r1a'::jsonb -> 'settled' -> 'refund_money' ->> 'amount')::numeric), 134995.5::numeric,
  'DR01a: settled.refund_money.amount is 134,995.5 IQD');
SELECT is((:'r1a'::jsonb -> 'settled' -> 'refund_money' ->> 'id_currency')::bigint, 5000::bigint,
  'DR01a: settled.refund_money.id_currency defaults to base IQD');
SELECT is((SELECT amount FROM public.reservation_transaction WHERE id_business = 901 AND id = (:'r1a'::jsonb ->> 'corrected')::bigint), 11.46::numeric,
  'DR01a: debt_payment copy holds $11.46 (snapped to 15,000 IQD)');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id = (:'r1a'::jsonb ->> 'corrected')::bigint), 15000::numeric,
  'DR01a: debt_payment copy snapped cleanly to 15,000 IQD');

-- same scenario refunded in USD (exact $103.05 back)
SELECT pg_temp.debt_bill() AS b1b \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR01b setup: USD 131');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 114.51, 5001, 'card')$$, :b1b)) ->> 'id')::bigint AS dp1b \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR01b setup: USD 1,310');
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true, 5001)$$, :dp1b)) AS r1b \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(trim_scale((:'r1b'::jsonb -> 'settled' -> 'refund_money' ->> 'amount')::numeric), 103.05::numeric,
  'DR01b: USD refund returns exact $103.05');
SELECT is((:'r1b'::jsonb -> 'settled' -> 'refund_money' ->> 'id_currency')::bigint, 5001::bigint,
  'DR01b: refund currency is USD');
SELECT is(pg_temp.sum_of(:b1b, 'overpayment'), 0::numeric, 'DR01b: overpayment nets to 0');

-- same scenario refunded in a third currency EUR (rate 1,450 -> €93.11 snapped to -134,995.5 IQD)
SELECT pg_temp.debt_bill() AS b1c \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR01c setup: USD 131');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 114.51, 5001, 'card')$$, :b1c)) ->> 'id')::bigint AS dp1c \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR01c setup: USD 1,310');
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true, %s)$$, :dp1c, :eur)) AS r1c \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(trim_scale((:'r1c'::jsonb -> 'settled' -> 'refund_money' ->> 'amount')::numeric), 93.11::numeric,
  'DR01c: EUR refund hands back €93.11 (ceil of 134,995.5 / 1,450)');
SELECT is(pg_temp.sum_of(:b1c, 'overpayment'), 0::numeric,
  'DR01c: EUR refund snaps to -134,995.5 IQD so overpayment nets to 0');

-- ── DR02: overpaid cash debt_payment with IQD change (rate 131 -> 1,310) checks drawer balance ──────────────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 50000, 5000)$$,
  'DR02 setup: 50,000 IQD in drawer (USD drawer starts at 0)');
SELECT pg_temp.debt_bill() AS b2 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR02 setup: USD 131');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 150, 5001, 'cash', NULL, 4650, 5000)$$, :b2)) ->> 'id')::bigint AS dp2 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR02 setup: USD 1,310');
-- refunding 176,850 IQD from a 45,350 IQD drawer must be refused
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true)$$, :dp2),
  'INSUFFICIENT_FUNDS', 'DR02: cash refund in IQD refused when IQD drawer has too little');
-- refunding $135 USD from the $150 USD drawer succeeds
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true, 5001)$$, :dp2)) AS r2 \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric, 'DR02: debt is 0');
SELECT is(pg_temp.sum_of(:b2, 'overpayment'), 0::numeric, 'DR02: overpayment nets to 0');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), 15::numeric,
  'DR02: USD drawer keeps $15 ($150 in - $135 refunded)');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), 45350::numeric,
  'DR02: IQD drawer keeps 45,350 (50,000 - 4,650 change already given)');
SELECT is(trim_scale((:'r2'::jsonb -> 'settled' -> 'refund_money' ->> 'amount')::numeric), 135::numeric,
  'DR02: refund_money reports $135 USD');

-- ── DR03: IQD debt_payment with USD change whose rate dropped (13,100 -> 1,310) ────────────────────────────────────
SELECT pg_temp.debt_bill() AS b3 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR03 setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 0.39, 5001)$$, :b3)) ->> 'id')::bigint AS dp3 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR03 setup: USD 1,310');
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS iqd3_before,
       (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd3_before \gset
-- fails before 0437: DEBT_OVERPAY (20,000 > 15,000 + 510.9)
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'change rate was 13,100', NULL, true)$$, :dp3)) AS r3 \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric, 'DR03: debt is 0');
SELECT is(pg_temp.sum_of(:b3, 'overpayment'), 0::numeric, 'DR03: overpayment nets to 0');
SELECT is(trim_scale((:'r3'::jsonb -> 'settled' ->> 'refund')::numeric), 4489.1::numeric,
  'DR03: 4,489.1 IQD excess refunded (20,000 - (15,000 + 510.9))');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), (:iqd3_before::numeric - 4489.1),
  'DR03: IQD drawer lowered by exact 4,489.1 refund');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), :usd3_before::numeric,
  'DR03: USD drawer unchanged (still -$0.39 change already given)');

-- ── DR04: short debt_payment without change (rate 13,100 -> 1,310): default vs write_off vs partial debt ──────────
SELECT pg_temp.debt_bill() AS b4a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR04a setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 1.15, 5001, 'card')$$, :b4a)) ->> 'id')::bigint AS dp4a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR04a setup: USD 1,310');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 13,100', NULL, true)$$, :dp4a)) AS r4a \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b4a), 13493.5::numeric, 'DR04a: default leaves 13,493.5 still owed on bill');
SELECT is(:'r4a'::jsonb -> 'settled', '{}'::jsonb, 'DR04a: no automatic write_off when customer still owes');

-- with p_settle_way = 'write_off' writes off shortfall as debt_write_off
SELECT pg_temp.debt_bill() AS b4b \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR04b setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 1.15, 5001, 'card')$$, :b4b)) ->> 'id')::bigint AS dp4b \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR04b setup: USD 1,310');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'write_off', 'rate was 13,100', NULL, true)$$, :dp4b)) AS r4b \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b4b), 0::numeric, 'DR04b: write_off settles full 13,493.5 shortfall to 0');
SELECT is(trim_scale((:'r4b'::jsonb -> 'settled' ->> 'debt_write_off')::numeric), 13493.5::numeric,
  'DR04b: settled.debt_write_off is 13,493.5');

-- partial debt payment (30,000 debt, $1.15 paid 15,065 leaving 14,935): write_off forgives only the 13,558.5 shortfall
SELECT pg_temp.debt_bill(2) AS b4c \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR04c setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 1.15, 5001, 'card')$$, :b4c)) ->> 'id')::bigint AS dp4c \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR04c setup: USD 1,310');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'write_off', 'rate was 13,100', NULL, true)$$, :dp4c)) AS r4c \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(trim_scale((:'r4c'::jsonb -> 'settled' ->> 'debt_write_off')::numeric), 13558.5::numeric,
  'DR04c: write_off covers only the 13,558.5 rate shortfall (15,065 - 1,506.5)');
SELECT is(pg_temp.open_debt(:b4c), 14935::numeric,
  'DR04c: unrelated unpaid 14,935 on the bill remains owed');

-- ── DR05: short debt_payment with cash change (13,100 -> 1,310) caps debt at what was owed + repeated revalue ──────
SELECT pg_temp.debt_bill() AS b5a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR05a setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 2, 5001, 'cash', NULL, 11200, 5000)$$, :b5a)) ->> 'id')::bigint AS dp5a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR05a setup: USD 1,310');
-- before 0437: open debt jumped to 23,580 on a 15,000 bill!
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 13,100', NULL, true)$$, :dp5a)) AS r5a \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b5a), 15000::numeric,
  'DR05a: open debt stays 15,000 (never inflated to 23,580)');
SELECT is(pg_temp.sum_of(:b5a, 'debt_write_off'), 8580::numeric,
  'DR05a: 8,580 cash-change loss written off as debt_write_off');
SELECT is(trim_scale((:'r5a'::jsonb -> 'settled' ->> 'debt_write_off')::numeric), 8580::numeric,
  'DR05a: settled.debt_write_off reports 8,580');

-- repeated revalue when rate moves UP (1,310 -> 1,350): must NOT write off a second 8,580; debt drops by 80
SELECT (:'r5a'::jsonb ->> 'corrected')::bigint AS dp5a_2 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1350, 'base_per_unit')$$, 'DR05a2 setup: USD 1,350');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate now 1,350', NULL, true)$$, :dp5a_2)) AS r5a2 \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b5a), 14920::numeric,
  'DR05a2: repeated revalue at higher rate lowers debt by 80 (no double write-off)');
SELECT is(pg_temp.sum_of(:b5a, 'debt_write_off'), 8580::numeric,
  'DR05a2: debt_write_off unchanged at 8,580');

-- repeated revalue when rate moves DOWN (1,350 -> 1,200): debt never rises above what was owed (14,920); writes off 300 drop
SELECT (:'r5a2'::jsonb ->> 'corrected')::bigint AS dp5a_3 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1200, 'base_per_unit')$$, 'DR05a3 setup: USD 1,200');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate now 1,200', NULL, true)$$, :dp5a_3)) AS r5a3 \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b5a), 14920::numeric,
  'DR05a3: repeated revalue at lower rate never raises debt above 14,920');
SELECT is(pg_temp.sum_of(:b5a, 'debt_write_off'), 8880::numeric,
  'DR05a3: writes off the 300 rate drop (8,580 + 300 = 8,880)');
-- full refund_bill of 15,000 wipes the 14,920 debt + 80 write-off with 0 cash out (net write-off = exact 8,800 loss)
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS iqd5_before \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 15000, 'cash', 'cancelled')$$, :b5a),
  'DR05a3: refund_bill(15,000) succeeds cleanly');
SELECT is(pg_temp.open_debt(:b5a), 0::numeric,
  'DR05a3: open debt is 0 after full refund_bill');
SELECT is(pg_temp.sum_of(:b5a, 'debt_write_off'), 8800::numeric,
  'DR05a3: net debt_write_off equals exact 8,800 cash-change loss (11,200 - 2,400)');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :iqd5_before::numeric,
  'DR05a3: 0 cash left the IQD drawer on refund_bill');

-- with p_settle_way = 'write_off' writes off all 23,580 (15,000 debt + 8,580 cash-change loss)
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR05b setup: USD 13,100');
SELECT pg_temp.debt_bill() AS b5b \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 2, 5001, 'cash', NULL, 11200, 5000)$$, :b5b)) ->> 'id')::bigint AS dp5b \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR05b setup: USD 1,310');
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'write_off', 'rate was 13,100', NULL, true)$$, :dp5b)) AS r5b \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT is(pg_temp.open_debt(:b5b), 0::numeric, 'DR05b: write_off brings open debt to 0');
SELECT is(pg_temp.sum_of(:b5b, 'debt_write_off'), 23580::numeric, 'DR05b: all 23,580 written off as debt_write_off');

-- ── DR06: revalued foreign refund (rate 131 -> 1,310) commits cleanly; second refund too; guards stay intact ──────
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 200, 5001)$$,
  'DR06 setup: $200 USD float for cash refunds');
SELECT pg_temp.bill() AS b6a \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b6a),
  'DR06a setup: 15,000 IQD bill paid cash');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6a AND type = 'payment') AS pay6a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR06a setup: USD 131');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'complaint', NULL, 5001)$$, :b6a),
  'DR06a setup: 5,000 IQD refund handed as $38.17 at mistyped 131');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6a AND type = 'refund') AS ref6a \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR06a setup: USD 1,310');
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd6_before \gset

-- fails before 0437 at commit: REFUND_MORE_THAN_PAID (net money = 15,000 - 50,002.7 = -35,002.7)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'rate was 131', NULL, true)$$, :ref6a),
  'DR06a: revaluing foreign refund commits cleanly at deferred constraint check');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b6a), 10000::numeric,
  'DR06a: closed bill stays balanced at 10,000');
SELECT is(pg_temp.sum_of(:b6a, 'write_off'), 45002.7::numeric,
  'DR06a: 45,002.7 rate loss recorded as write_off');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), :usd6_before::numeric,
  'DR06a: USD drawer unchanged ($38.17 really left)');

-- guards stay intact after refund revalue: cannot cancel original payment, insert extra refund, or raise refund amount
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'try cancel', gen_random_uuid())$$, :pay6a),
  'REFUND_MORE_THAN_PAID', 'DR06a guard: cancelling original +15,000 payment still refused');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    payment_method, amount, amount_in_base_currency, id_staff, note)
    VALUES (901, %s, 5000, 1, 'refund', 'cash', -100, 0, 5003, 'extra')$$, :b6a)),
  'REFUND_MORE_THAN_PAID', 'DR06a guard: direct extra refund insert still refused');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6a AND type = 'refund' AND id_corrected_transaction = :ref6a) AS ref6a_2 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1320, 'base_per_unit')$$, 'DR06a guard setup: USD 1,320');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 50, NULL, 'inflate', NULL, true)$$, :ref6a_2),
  'REFUND_MORE_THAN_PAID', 'DR06a guard: raising refund amount with p_revalue = true still refused');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR06a guard cleanup: USD 1,310');

-- two mistyped foreign refunds on the same bill both commit when revalued one after the other
SELECT pg_temp.bill() AS b6b \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b6b),
  'DR06b setup: 15,000 IQD bill paid cash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR06b setup: USD 131');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'first', NULL, 5001)$$, :b6b),
  'DR06b setup: first $38.17 refund');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6b AND type = 'refund') AS ref6b_1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'second', NULL, 5001)$$, :b6b),
  'DR06b setup: second $38.17 refund');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b6b AND type = 'refund') AS ref6b_2 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR06b setup: USD 1,310');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'fix first', NULL, true)$$, :ref6b_1),
  'DR06b: revaluing first foreign refund commits');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'fix second', NULL, true)$$, :ref6b_2),
  'DR06b: revaluing second foreign refund on same bill also commits');
SELECT is(pg_temp.sum_of(:b6b, 'write_off'), 90005.4::numeric,
  'DR06b: both rate losses (90,005.4) written off');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b6b), 5000::numeric,
  'DR06b: bill balanced at 5,000');

-- ── DR07: attacks, validation, permissions, idempotency, drift ─────────────────────────────────────────────────────
SELECT pg_temp.debt_bill() AS b7 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 131, 'base_per_unit')$$, 'DR07 setup: USD 131');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 114.51, 5001, 'card')$$, :b7)) ->> 'id')::bigint AS dp7 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR07 setup: USD 1,310');

-- raising p_amount with p_revalue = true is still refused with DEBT_OVERPAY (only true rate revalue splits excess)
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 200, NULL, 'raise amt', NULL, true)$$, :dp7),
  'DEBT_OVERPAY', 'DR07: raising p_amount with p_revalue = true still refused DEBT_OVERPAY');
-- moving debt_payment to another customer (0 debt on this bill) with p_revalue = true is still refused DEBT_OVERPAY
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, 'move cust', NULL, true)$$, :dp7, :cust2),
  'DEBT_OVERPAY', 'DR07: moving to 0-debt customer with p_revalue = true still refused DEBT_OVERPAY');
-- invalid settle_way when overpaid
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'write_off', 'bad settle', NULL, true)$$, :dp7),
  'INVALID_VALUE', 'DR07: settle_way write_off refused when debt payment is overpaid');
-- inactive refund currency refused
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(%s, 'EUR', '€', false)$$, :eur), 'DR07 setup: turn off EUR');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'off cur', NULL, true, %s)$$, :dp7, :eur),
  'NOT_FOUND', 'DR07: inactive p_refund_id_currency refused NOT_FOUND');
-- permission & business isolation
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'no perm', NULL, true)$$, :dp7),
  'NO_PERMISSION', 'DR07: staff without corrections refused');
SELECT atk.refused(atk.owner(902), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'other biz', NULL, true)$$, :dp7),
  'NOT_FOUND', 'DR07: another business cannot reach row');

-- invalid settle_way when short
SELECT pg_temp.debt_bill() AS b7s \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 13100, 'base_per_unit')$$, 'DR07s setup: USD 13,100');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 1.15, 5001, 'card')$$, :b7s)) ->> 'id')::bigint AS dp7s \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1310, 'base_per_unit')$$, 'DR07s setup: USD 1,310');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, 'cash', 'bad settle', NULL, true)$$, :dp7s),
  'INVALID_VALUE', 'DR07: settle_way cash refused when debt payment is short');

-- idempotent retry with same request_key + revaluing copy again at same rate refused
SELECT gen_random_uuid() AS rk7 \gset
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(%L, %s, NULL, NULL, NULL, NULL, NULL, 'rate 131', NULL, true, 5001)$$, :'rk7', :dp7)) AS r7_1 \gset
SET CONSTRAINTS ALL IMMEDIATE; SET CONSTRAINTS ALL DEFERRED;
SELECT atk.val(atk.owner(901), format($$SELECT public.correct_transaction(%L, %s, NULL, NULL, NULL, NULL, NULL, 'rate 131', NULL, true, 5001)$$, :'rk7', :dp7)) AS r7_2 \gset
SELECT is(:'r7_2'::jsonb, :'r7_1'::jsonb, 'DR07: retry with same request_key returns identical result');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b7 AND type = 'overpayment'), 2,
  'DR07: retry created no duplicate overpayment rows');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, NULL, NULL, 'again', NULL, true)$$, (:'r7_1'::jsonb ->> 'corrected')::bigint),
  'INVALID_VALUE', 'DR07: revaluing again at the same rate is refused INVALID_VALUE');

-- zero drift across all cached summaries, debts, and bills
SELECT is(atk.drift(), '', 'DR07: zero drift across every summary, customer debt, and bill');

SELECT * FROM finish();
ROLLBACK;

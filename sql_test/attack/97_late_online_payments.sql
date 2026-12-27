-- sql_test/attack/97_late_online_payments.sql — ONLINE PAYMENT GATEWAY RULE point 10 (0424, 0425, 0438, cloud):
-- an online payment paid after its bill was closed is recorded directly onto reservation_transaction as
-- type = 'overpayment' (payment_method = 'card') and returned via refund_overpayment (list_overpaid_bills).
-- Any non-BILL_CLOSED failure inside finish_online_payment undoes the call so the try stays waiting.
-- Legacy pre-0424 add_take_money / cloud-relay functions were dropped in 0438/0439.
-- c1 sits at 901's bill 5000 (table 5, a cola of 1,500), c2 at 5001 (table 6, a cola).
-- Categories A (another business), C (permission), D (anonymous), E (direct writes), F (bad values), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway cloud function's role (as 92_pay_online.sql)
CREATE FUNCTION pg_temp.pay(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    SET LOCAL ROLE fasolya_payments;
    EXECUTE p_sql;
    RESET ROLE;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $f$;
-- a customer's try, given ZainCash's id
CREATE FUNCTION pg_temp.try(p_c uuid, p_amount numeric, p_ref text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_id bigint;
BEGIN
  v_id := (atk.val(atk.cust(p_c), format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', 'custom', p_amount)) ->> 'id')::bigint;
  PERFORM pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', v_id, p_ref));
  RETURN v_id;
END $f$;
CREATE FUNCTION pg_temp.drawer() RETURNS numeric LANGUAGE sql AS
  $f$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 $f$;

SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'LP setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'LP setup: 901 switches it on');

-- ---------------------------------------------------------------- LP01: any failure but a closed bill undoes the call
SELECT pg_temp.try(atk.c(2), 500, 'zc-lp-0') AS t0 \gset
CREATE FUNCTION pg_temp.boom() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_catalog.current_setting('test.boom', true) = 'code' THEN PERFORM public.fn_raise('TEST_FAILURE', 'a failure nobody foresaw', NULL, NULL); END IF;
  IF pg_catalog.current_setting('test.boom', true) = 'state' THEN RAISE division_by_zero; END IF;
  RETURN NEW;
END $f$;
CREATE TRIGGER lp_boom BEFORE INSERT ON public.reservation_transaction FOR EACH ROW EXECUTE FUNCTION pg_temp.boom();
SET LOCAL test.boom = 'code';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), 'TEST_FAILURE',
  'LP01 a failure with another code: the call is refused');
SET LOCAL test.boom = 'state';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), '22012',
  'LP01 a failure of another kind: refused too');
SELECT is((SELECT row(status, paid_at IS NULL, id_reservation_transaction IS NULL)::text FROM public.customer_online_payment WHERE id = :t0),
  row('pending', true, true)::text, 'LP01 the try still waits, never paid with no bill row');
SET LOCAL test.boom = 'off';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), 'ok', 'LP01 asked again once it works');
SELECT is((SELECT row(status, id_reservation_transaction IS NOT NULL)::text FROM public.customer_online_payment WHERE id = :t0),
  row('paid', true)::text, 'LP01 on the bill');
DROP TRIGGER lp_boom ON public.reservation_transaction;

-- ---------------------------------------------------------------- LP02: paid after the bill closed → recorded on reservation_transaction as 'overpayment'
-- and returned via refund_overpayment (in cash or card), never through add_take_money
SELECT pg_temp.try(atk.c(1), 1000, 'zc-lp-1') AS t1 \gset
SELECT pg_temp.try(atk.c(1), 500, 'zc-lp-2') AS t2 \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash')$$,
  'LP setup: the cashier closes table 5 with 1,500 cash while c1 is still at ZainCash');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok', 'LP02 ZainCash says paid');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t2, 'SUCCESS')), 'ok', 'LP02 and the other');
SELECT is((SELECT string_agg(t.type::text || ':' || trim_scale(t.amount), ' ' ORDER BY p.id)
             FROM public.customer_online_payment p
             JOIN public.reservation_transaction t ON t.id_business = p.id_business AND t.id = p.id_reservation_transaction
            WHERE p.id IN (:t1, :t2)),
  'overpayment:1000 overpayment:500', 'LP02 both recorded directly on reservation_transaction as overpayment');
SELECT is((SELECT (e ->> 'overpaid')::numeric FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), 'SELECT public.list_overpaid_bills()')) e
            WHERE (e ->> 'id_reservation')::bigint = 5000),
  1500.000, 'LP02 bill 5000 appears in list_overpaid_bills with 1,500 overpaid');
SELECT is(atk.val(atk.staff(902, 5003), 'SELECT public.list_overpaid_bills()'), '[]'::jsonb, 'LP02 (A) another business sees none');

SELECT pg_temp.drawer() AS d0 \gset
SELECT gen_random_uuid() AS k1 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.refund_overpayment(%L, 5000, 1000, 'cash', 'returned cash')$$, :'k1')) AS r1 \gset
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP02 cash refund_overpayment lowers drawer by 1,000');
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.refund_overpayment(%L, 5000, 1000, 'cash', 'returned cash')$$, :'k1')),
  :'r1'::jsonb, 'LP02 (R) retry with same key returns first result');
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP02 (R) drawer lowered once');
SELECT atk.allowed(atk.owner(901), $$SELECT public.refund_overpayment(gen_random_uuid(), 5000, 500, 'card', 'returned in ZainCash')$$,
  'LP02 remaining 500 returned via card');
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP02 card refund_overpayment leaves drawer unchanged');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), 'SELECT public.list_overpaid_bills()')) e
            WHERE (e ->> 'id_reservation')::bigint = 5000), 0::bigint, 'LP02 cleared from list_overpaid_bills once fully returned');
SELECT is((SELECT count(*) FROM public.add_take_money WHERE id_business = 901 AND note LIKE '%online payment%'), 0::bigint,
  'LP02 zero add_take_money rows written: everything went through reservation_transaction');

-- ---------------------------------------------------------------- LP03 (E): table rules still hold
SELECT throws_ok(format('UPDATE public.customer_online_payment SET status = %L WHERE id = %s', 'refunded', :t0), '23514', NULL,
  'LP03 a payment on its bill can never be marked refunded, even written straight into the table');
SELECT is(atk.run(atk.staff(901, 5003), format('UPDATE public.customer_online_payment SET status = %L WHERE id = %s', 'refunded', :t0)), '42501',
  'LP03 no login writes the table');

-- ---------------------------------------------------------------- LP04: all legacy pre-0424 late online payment functions are dropped (0438, 0439)
SELECT is(to_regprocedure(f), NULL, 'LP04 legacy function dropped: ' || f)
  FROM unnest(ARRAY[
    'public.list_late_online_payments()',
    'public.list_late_online_payments_server()',
    'public.give_back_online_payment(uuid,bigint,boolean)',
    'public.give_back_online_payment_server(uuid,bigint)',
    'public.fn_late_online_payments(bigint)',
    'public.fn_give_back_online_payment(bigint,bigint)',
    'public.record_online_payment_given_back(bigint,bigint,bigint,numeric,bigint,text,boolean)'
  ]) f;

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/105_paid_try_holds_hybrid_bill.sql — ONLINE PAYMENT GATEWAY RULE point 7 (0338, cloud): on a hybrid business
-- a try already paid holds its bill until the cloud's bill shows it. The bill lives on the shop PC, so the cloud's
-- reservation.paid stays 0 until the PC takes the payment and syncs; before 0338 start_online_payment counted only the tries
-- on the provider's page, and a second "Pay full" charged the whole bill again (audit #2). 901's bill 5000 holds one cola
-- (1,500); c1 sits at it. Categories A (another bill), M (modes), R (retry: the same taps after the PC took it).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway cloud function's role (as 95_pay_online_shop_pc.sql)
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
-- c1 starts a try and the provider says paid: what the customer's return (or the sweep) records
CREATE FUNCTION pg_temp.paid(p_choice text, p_amount numeric) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_id bigint;
BEGIN
  v_id := (atk.val(atk.cust(atk.c(1)), format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)',
    p_choice, COALESCE(p_amount::text, 'NULL'))) ->> 'id')::bigint;
  PERFORM pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', v_id, 'zc-hold-' || v_id));
  PERFORM pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', v_id, 'SUCCESS'));
  RETURN v_id;
END $f$;
CREATE FUNCTION pg_temp.full() RETURNS text LANGUAGE sql AS $f$
  SELECT $q$SELECT public.start_online_payment(gen_random_uuid(), 901, 'full', NULL)$q$ $f$;

SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'PH setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'PH setup: 901 switches it on');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as 95_pay_online_shop_pc

-- ---------------------------------------------------------------- PH01 (M): part paid, only the rest is left
SELECT pg_temp.paid('custom', 1000) AS t1 \gset
SELECT is((SELECT row(status, taken_at IS NULL)::text FROM public.customer_online_payment WHERE id = :t1), row('paid', true)::text,
  'PH01 setup: 1,000 paid, the shop PC has not taken it');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = 5000), 0::numeric,
  'PH01 setup: the cloud''s bill still says 0 paid');
SELECT atk.val(atk.cust(atk.c(1)), pg_temp.full()) AS f1 \gset
SELECT is((:'f1'::jsonb ->> 'amount')::numeric, 500::numeric,
  'PH01 Pay full asks only the 500 left: the 1,000 paid is on its way (before 0338: 1,500)');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', (:'f1'::jsonb ->> 'id')::bigint, 'EXPIRED')), 'ok',
  'PH01 setup: that Pay full is left unpaid (expired)');

-- ---------------------------------------------------------------- PH02 (M): all paid, nothing more
SELECT pg_temp.paid('custom', 500) AS t2 \gset
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.full(), 'PAYMENT_WAITING', 'PH02 the whole bill is paid online: Pay full is refused (before 0338: 1,500 more)');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1)$$, 'PAYMENT_WAITING',
  'PH02 and so is 1 dinar');

-- ---------------------------------------------------------------- PH03 (R): taken by the PC, its row not on the cloud yet
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t1, 'id_reservation_transaction', 987651),
                    jsonb_build_object('id', :t2, 'id_reservation_transaction', 987652)))) ->> 'marked', '2', 'PH03 setup: the shop PC took both');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.full(), 'PAYMENT_WAITING', 'PH03 still on their way until their rows reach the cloud''s bill');

-- ---------------------------------------------------------------- PH04 (A): another bill's paid try holds only its own bill
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901 AND id_reservation = 5001 AND status = 'paid'), 0::bigint,
  'PH04 setup: nothing paid on bill 5001');
SELECT atk.val(atk.cust(atk.c(2)), pg_temp.full()) AS f2 \gset
SELECT is((:'f2'::jsonb ->> 'amount')::numeric, 1500::numeric,
  'PH04 c2 at bill 5001 still pays its own 1,500: bill 5000''s payments do not hold it');

-- ---------------------------------------------------------------- PH05 (M): a cloud business is unchanged
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
SELECT is((atk.val(atk.cust(atk.c(1)), pg_temp.full()) ->> 'amount')::numeric, 1500::numeric,
  'PH05 on the cloud the bill''s own paid amount counts: paid tries with no bill row there (test rows) hold nothing');

SELECT * FROM finish();
ROLLBACK;

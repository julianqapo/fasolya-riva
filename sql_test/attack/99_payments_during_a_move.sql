-- sql_test/attack/99_payments_during_a_move.sql — ONLINE PAYMENT GATEWAY RULE point 11 (0307, cloud): no new online payment
-- while 901 moves between the cloud and its shop PC, and the move waits for the payments already started. c1 sits at 901's bill
-- 5000 (one cola); c3 at 902's. To the shop PC: a try still on ZainCash's page keeps the cloud from freezing
-- (PAYMENTS_IN_PROGRESS). Back to the cloud: get_sync_position counts the try, then the payment paid and not taken yet, and
-- the PC locks only at 0. The table refuses a new try during a move by itself (trg_online_payment_not_during_move).
-- Categories A (another business), C (permission), E (direct writes), M (modes), R (retry).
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
-- a statement run straight on the table, past every function: 'ok' or the code it was refused with
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $f$;
CREATE FUNCTION pg_temp.start(p_b bigint, p_key uuid DEFAULT gen_random_uuid()) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.start_online_payment(%L, %s, %L, 500)', p_key, p_b, 'custom') $f$;
-- what 901's shop PC is told: the online payments a move waits for
CREATE FUNCTION pg_temp.waiting() RETURNS integer LANGUAGE sql AS
  $f$ SELECT (atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()')
       ->> 'online_payments_waiting')::integer $f$;
-- ZainCash starts a try and answers it, as the payment-gateway cloud function records it
CREATE FUNCTION pg_temp.zaincash(p_b bigint, p_id bigint, p_paid boolean) RETURNS text LANGUAGE sql AS
  $f$ SELECT pg_temp.pay(format('SELECT public.set_online_payment_ref(%s, %s, %L)', p_b, p_id, 'zc-mv-' || p_id))
          || '/' || pg_temp.pay(format('SELECT public.finish_online_payment(%s, %s, %L, %L)', p_b, p_id, p_paid,
                                       CASE WHEN p_paid THEN 'SUCCESS' ELSE 'FAILED' END)) $f$;

-- 901 and 902 save ZainCash and switch it on, while both work on the cloud
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(%s, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)', b,
  (SELECT id FROM public.staff WHERE id_business = b AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok',
  'MV setup: ' || b || ' saves ZainCash') FROM unnest(ARRAY[901, 902]) b;
SELECT atk.allowed(atk.owner(b), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'MV setup: ' || b || ' switches it on')
  FROM unnest(ARRAY[901, 902]) b;

-- ---------------------------------------------------------------- MV01 (M): no move, nothing paused
SELECT gen_random_uuid() AS k1 \gset
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :'k1')) ->> 'id')::bigint AS t1 \gset
SELECT ok(:t1 IS NOT NULL, 'MV01 allowed: c1 starts paying 500 with no move asked');
SELECT is(pg_temp.waiting(), 0, 'MV01 no move asked: the PC is told 0, although c1 is on ZainCash''s page');

-- ---------------------------------------------------------------- MV02: Switch to the shop PC pauses new payments
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.set_owner_pos_login('boss', 'Pass#1234'), public.request_mode_switch('hybrid')$$,
  'MV02 setup: the owner asks to switch to the shop PC');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901), 'PAYMENTS_PAUSED', 'MV02 refused: no new try while the move is asked');
SELECT atk.refused(atk.cust(atk.c(2)), pg_temp.start(901), 'PAYMENTS_PAUSED', 'MV02 refused: nor anyone else''s at the place');
SELECT is(atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :'k1')) ->> 'id', :t1::text,
  'MV02 (R) c1''s "Try again" of the try started before gives that same try back');
SELECT is(pg_temp.waiting(), 1, 'MV02 the PC is told c1''s try is on its way');
-- (A) another place's customers are not paused by 901's move, and their tries are not 901's
SELECT ok((atk.val(atk.cust(atk.c(3)), pg_temp.start(902)) ->> 'id') IS NOT NULL, 'MV02 (A) allowed: c3 pays at 902 meanwhile');
SELECT is(pg_temp.waiting(), 1, 'MV02 (A) 902''s try is not counted for 901');

-- ---------------------------------------------------------------- MV03: the cloud does not freeze while c1 is paying
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('freeze_for_hybrid')$$,
  'PAYMENTS_IN_PROGRESS', 'MV03 refused: no freeze while c1 is on ZainCash''s page (the PC asks again)');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'cloud', 'MV03 901 still works on the cloud');
SELECT is(pg_temp.zaincash(901, :t1, false), 'ok/ok', 'MV03 setup: c1''s payment did not go through');
SELECT is(pg_temp.waiting(), 0, 'MV03 nothing on its way any more');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('freeze_for_hybrid')$$,
  'MV03 allowed: now the cloud freezes');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'hybrid', 'MV03 901 works on its shop PC');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901), 'PAYMENTS_PAUSED', 'MV03 refused: still paused while the PC copies');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('hybrid_started')$$,
  'MV03 setup: the PC finished its copy');
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start(901)) ->> 'id')::bigint AS t2 \gset
SELECT ok(:t2 IS NOT NULL, 'MV03 allowed: the move is over, c1 pays online again');

-- ---------------------------------------------------------------- MV04: Move back to the cloud waits for c1's payment
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_mode_switch('cloud')$$, 'MV04 setup: the owner asks to move back to the cloud');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901), 'PAYMENTS_PAUSED', 'MV04 refused: no new try during this move either');
SELECT is(pg_temp.waiting(), 1, 'MV04 the PC is told c1''s try is on its way, so it does not lock');
SELECT is(pg_temp.zaincash(901, :t2, true), 'ok/ok', 'MV04 setup: ZainCash says paid');
SELECT is(pg_temp.waiting(), 1, 'MV04 paid but not on its bill at the shop PC yet: still waited for');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t2, 'id_reservation_transaction', 9001)))) ->> 'marked', '1', 'MV04 setup: the PC put it on its bill');
SELECT is(pg_temp.waiting(), 0, 'MV04 nothing on its way: the PC may lock');
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.cancel_move_to_cloud()$$, 'MV04 setup: the owner cancels the move');
SELECT ok((atk.val(atk.cust(atk.c(1)), pg_temp.start(901)) ->> 'id') IS NOT NULL, 'MV04 allowed: cancelled, c1 pays online again');
SELECT is(pg_temp.waiting(), 0, 'MV04 no move asked: 0 again, although c1 is on ZainCash''s page');

-- ---------------------------------------------------------------- MV05 (E): the table refuses a try during a move by itself
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_mode_switch('cloud')$$, 'MV05 setup: the owner asks again');
SELECT is(pg_temp.direct(format($s$INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer,
  id_business_payment_gateway, amount, id_currency, request_key) VALUES (901, 5000, %L,
  (SELECT id FROM public.business_payment_gateway WHERE id_business = 901 AND provider = 'zaincash'), 500, 5000, gen_random_uuid())$s$,
  atk.c(1))), 'PAYMENTS_PAUSED', 'MV05 a try written straight into the table, past start_online_payment, is refused');
SELECT is(pg_temp.direct(format($s$INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer,
  id_business_payment_gateway, amount, id_currency, request_key) VALUES (902, 5000, %L,
  (SELECT id FROM public.business_payment_gateway WHERE id_business = 902 AND provider = 'zaincash'), 500, 5000, gen_random_uuid())$s$,
  atk.c(3))), 'ok', 'MV05 (A) the guard reads only its own business: 902''s row goes in');

-- ---------------------------------------------------------------- MV06 (C): guards
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server', 'fasolya_payments']) r
            WHERE has_function_privilege(r, 'public.fn_online_payments_waiting(bigint)', 'EXECUTE')), 0::bigint,
  'MV06 guard: the count is never called by a login');
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.customer_online_payment'::regclass
            AND tgname = 'trg_online_payment_not_during_move' AND tgenabled <> 'D'), 1::bigint, 'MV06 guard: the table''s own pause is on');
-- every function that starts a try checks the move first, so a new way to pay online cannot skip it
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~* 'INSERT\s+INTO\s+public\.customer_online_payment' AND p.prosrc !~ 'switch_requested_to'), NULL,
  'MV06 guard: every function that starts an online payment checks for a move (PAYMENTS_PAUSED)');
-- 0407: finish_online_payment takes the business lock before customer_online_payment, matching close_bill, record_payment,
-- record_debt_payment and switch_step (no 40P01 deadlock and no race with freeze_for_hybrid)
SELECT ok((SELECT strpos(p.prosrc, 'pg_advisory_xact_lock(p_id_business)') > 0
              AND strpos(p.prosrc, 'pg_advisory_xact_lock(p_id_business)') < strpos(p.prosrc, 'FROM public.customer_online_payment')
             FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'finish_online_payment'),
  'MV06 guard (0407): finish_online_payment acquires the business lock before locking customer_online_payment');

SELECT * FROM finish();
ROLLBACK;

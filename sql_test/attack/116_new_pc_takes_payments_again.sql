-- sql_test/attack/116_new_pc_takes_payments_again.sql — NEW SHOP PC TAKES AGAIN (0375, cloud; ONLINE PAYMENT GATEWAY RULE
-- point 8): approve_local_server gives back to the list every paid online payment the PC before took whose payment row never
-- reached the cloud, so the PC approved now takes it. 901 (hybrid) has bill 5000 with one cola (1,500); c1 sits at it and
-- pays in parts with ZainCash. Fails before 0375: the payment stayed marked taken, was never listed for the new PC and was
-- not on Corrections. Categories A (another business's approval), C (who may approve), M (modes), R (approved twice).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS old_pc \gset
SELECT atk.server(901, 'server', atk.pc('riva new')) AS new_pc \gset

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
-- c1 pays p_amount of bill 5000 and ZainCash says paid: what the customer's return (or the sweep) records
CREATE FUNCTION pg_temp.paid(p_amount numeric) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_id bigint;
BEGIN
  v_id := (atk.val(atk.cust(atk.c(1)), format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', 'custom', p_amount)) ->> 'id')::bigint;
  PERFORM pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', v_id, 'zc-new-pc-' || v_id));
  PERFORM pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', v_id, 'SUCCESS'));
  RETURN v_id;
END $f$;
-- the shop PC tells the cloud it took a payment, with the payment row it made (none: its bill was closed)
CREATE FUNCTION pg_temp.took(p_pc jsonb, p_id bigint, p_row bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT atk.val(p_pc, format('SELECT public.mark_online_payments_taken(%L::jsonb)',
    jsonb_build_array(jsonb_build_object('id', p_id, 'id_reservation_transaction', p_row)))) ->> 'marked' $f$;
-- a payment's taken mark and row, as text
CREATE FUNCTION pg_temp.mark(p_id bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT row(status, taken_at IS NOT NULL, id_reservation_transaction)::text FROM public.customer_online_payment WHERE id = p_id $f$;
-- the ids a PC is given to take, and the ids Corrections lists for it
CREATE FUNCTION pg_temp.listed(p_pc jsonb) RETURNS bigint[] LANGUAGE sql AS $f$
  SELECT COALESCE(array_agg((e ->> 'id')::bigint ORDER BY (e ->> 'id')::bigint), '{}')
    FROM jsonb_array_elements(atk.val(p_pc, 'SELECT public.list_online_payments()')) e $f$;
CREATE FUNCTION pg_temp.late(p_pc jsonb) RETURNS bigint[] LANGUAGE sql AS $f$
  SELECT COALESCE(array_agg((e ->> 'id')::bigint ORDER BY (e ->> 'id')::bigint), '{}')
    FROM jsonb_array_elements(atk.val(p_pc, 'SELECT public.list_late_online_payments_server()')) e $f$;

SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'NP setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'NP setup: 901 switches it on');
-- a payment row that IS on the cloud: 100 in cash on bill 5000 (it stands for a row the old PC's sync did send)
SELECT (atk.val(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 100, 5000, 'cash')$$) ->> 'payment')::bigint AS arrived \gset
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as 95_pay_online_shop_pc

-- c1 pays four times; the old PC takes three: 300 (its row reached the cloud), 400 (its row never did), 200 (the bill was
-- closed on the PC: no row), and has not looked at the last 150 yet; a fifth try is still on ZainCash's page
SELECT pg_temp.paid(300) AS sent \gset
SELECT pg_temp.paid(400) AS lost \gset
SELECT pg_temp.paid(200) AS norow \gset
SELECT pg_temp.paid(150) AS fresh \gset
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 50)$$) ->> 'id')::bigint AS waiting \gset
SELECT is(pg_temp.took(:'old_pc', :sent, :arrived), '1', 'NP setup: the old PC took the 300, its row is on the cloud');
SELECT is(pg_temp.took(:'old_pc', :lost, 987651), '1', 'NP setup: the old PC took the 400 with row 987651, which its sync never sent');
SELECT is(pg_temp.took(:'old_pc', :norow, NULL), '1', 'NP setup: the old PC took the 200 with no row (its bill was closed)');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id = 987651), 0::bigint, 'NP setup: row 987651 is not on the cloud');

-- ---------------------------------------------------------------- NP01: the lost payment is in no list (the gap)
SELECT is(pg_temp.listed(:'old_pc'), ARRAY[:fresh]::bigint[], 'NP01 the old PC is given only the 150 it has not looked at');
SELECT is(pg_temp.late(:'old_pc'), ARRAY[:norow]::bigint[], 'NP01 Corrections lists only the 200 with no row');

-- ---------------------------------------------------------------- NP02 (A, C): nothing changes until 901's owner approves
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.request_local_server(%L)', atk.secret('riva new')), 'NP02 setup: a waiter asks from the new PC');
SELECT is(pg_temp.mark(:lost), row('paid', true, 987651)::text, 'NP02 a PC that only waits changes nothing');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.approve_local_server(%L)', atk.pc('riva new')), 'NO_PERMISSION', 'NP02 staff with every permission cannot approve');
SELECT atk.refused(atk.owner(901), format('SELECT public.approve_local_server(%L)', atk.pc('riva new')), 'EMAIL_LOGIN_NEEDED', 'NP02 nor the owner''s POS login');
SELECT is(pg_temp.mark(:lost), row('paid', true, 987651)::text, 'NP02 a refused approval changes nothing');
-- another business approving its own new PC never touches 901's payments (BUSINESS ISOLATION)
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('clinic new')), 'NP02 setup: 902''s new PC asks');
SELECT atk.allowed(atk.owner_email(902), format('SELECT public.approve_local_server(%L)', atk.pc('clinic new')), 'NP02 setup: 902''s owner approves it');
SELECT is(pg_temp.mark(:lost), row('paid', true, 987651)::text, 'NP02 902''s approval leaves 901''s payment as it was');

-- ---------------------------------------------------------------- NP03: 901's owner approves the new PC
SELECT atk.allowed(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('riva new')), 'NP03 the owner approves the new PC');
SELECT is(pg_temp.mark(:lost), row('paid', false, NULL::bigint)::text, 'NP03 the 400 whose row never arrived is not taken any more (before 0375: still taken)');
SELECT is(pg_temp.mark(:sent), row('paid', true, :arrived::bigint)::text, 'NP03 the 300 whose row arrived keeps its mark and its row');
SELECT is(pg_temp.mark(:norow), row('paid', true, NULL::bigint)::text, 'NP03 the 200 taken with no row stays for Corrections');
SELECT is(pg_temp.mark(:fresh), row('paid', false, NULL::bigint)::text, 'NP03 the 150 nobody took is as it was');
SELECT is(pg_temp.mark(:waiting), row('pending', false, NULL::bigint)::text, 'NP03 the try still on ZainCash''s page is as it was');
SELECT is(pg_temp.listed(:'new_pc'), ARRAY[:lost, :fresh]::bigint[], 'NP03 the new PC is given the 400 and the 150');
SELECT atk.refused(:'old_pc', 'SELECT public.list_online_payments()', 'SERVER_REPLACED', 'NP03 the old PC is given nothing more');
SELECT atk.refused(:'old_pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :lost, 'id_reservation_transaction', 987651))), 'SERVER_REPLACED', 'NP03 and cannot mark it again');
-- the customer's bill counts the 400 as on its way before and after: 1,500 less the 100 cash, the 400, the 150 and the 50 on the page
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 801)$$, 'OVERPAY',
  'NP03 c1 cannot pay 801: 800 is left, the 400 still counted as on its way');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', :waiting, 'EXPIRED')), 'ok', 'NP03 setup: the try on the page expires');

-- ---------------------------------------------------------------- NP04: the new PC takes them; the next approval finds nothing
SELECT is(pg_temp.took(:'new_pc', :lost, 41), '1', 'NP04 the new PC puts the 400 on its bill and marks it with its own row');
SELECT is(pg_temp.took(:'new_pc', :fresh, NULL), '1', 'NP04 and finds the 150''s bill closed: no row');
SELECT is(pg_temp.listed(:'new_pc'), '{}'::bigint[], 'NP04 nothing waits');
SELECT is(pg_temp.late(:'new_pc'), ARRAY[:norow, :fresh]::bigint[], 'NP04 Corrections lists the two with no row, to give back');
-- (R) the same approval again: no PC waits, nothing changes
SELECT atk.refused(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('riva new')), 'SERVER_NOT_PENDING', 'NP04 approved twice: refused');
SELECT is(pg_temp.mark(:lost), row('paid', true, 41::bigint)::text, 'NP04 the 400 keeps the new PC''s mark');

-- ---------------------------------------------------------------- NP05 (M): a business on the cloud: an approval changes no payment,
-- not even the 400, whose row 41 is not on the cloud (a real move waits for it; here the mode is set by hand)
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;   -- a test setup step
SELECT md5(string_agg(p::text, '|' ORDER BY id)) AS before FROM public.customer_online_payment p WHERE id_business = 901 \gset
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.request_local_server(%L)', atk.secret('riva printer')), 'NP05 setup: a PC for the printers asks');
SELECT atk.allowed(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('riva printer')), 'NP05 the owner approves it');
SELECT is((SELECT md5(string_agg(p::text, '|' ORDER BY id)) FROM public.customer_online_payment p WHERE id_business = 901), :'before',
  'NP05 every payment row is as it was');

SELECT * FROM finish();
ROLLBACK;

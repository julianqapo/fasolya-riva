-- sql_test/attack/92_pay_online.sql — ONLINE PAYMENT GATEWAY RULE point 6 (0296, cloud): the customer's "Pay online". c1 sits
-- at 901's bill 5000 (table 5, the waiter's cola from _setup); c5 joins it; each orders from the app and 901 accepts: c1's two
-- dishes are 30,000, the bill 48,000. Only a seated customer starts a try, only when 901 switched ZainCash on; the database
-- works out the amount (full, mine, custom); tries waiting at ZainCash are counted, so the bill is never paid twice; only the
-- payment-gateway cloud function's role (fasolya_payments) finishes a try, once; a paid try puts a card payment with no staff
-- member on a cloud business's bill; a try without the provider's page holds the bill a minute and gets no page after it (0317). Categories A (another business), C (permission), D (anonymous), E (direct writes),
-- F (bad values), M (modes), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway cloud function's role (as 91_payment_gateway.sql)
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
CREATE FUNCTION pg_temp.start(p_choice text, p_amount numeric DEFAULT NULL) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', p_choice, COALESCE(p_amount::text, 'NULL')) $f$;
CREATE FUNCTION pg_temp.left5000() RETURNS numeric LANGUAGE sql AS
  $f$ SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = 5000 $f$;

-- c5 sits down at c1's table; each orders from the phone and 901 accepts
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'PO setup: c5 joins c1''s table');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'PO setup: c1 orders two dishes');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":1}]', 'on_site', NULL, NULL)$$,
  'PO setup: c5 orders a dish and a cola');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'PO setup: 901 accepts c1''s');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'PO setup: 901 accepts c5''s');
SELECT is(pg_temp.left5000(), 48000::numeric, 'PO setup: 48,000 left on the bill');

-- ---------------------------------------------------------------- PO01: not before the owner switched ZainCash on
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('full'), 'PAYMENTS_OFF', 'PO01 no ZainCash account: no Pay online');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'pay_online', 'false'::jsonb, 'PO01 the bill says so');
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'PO setup: 901 saves ZainCash');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('full'), 'PAYMENTS_OFF', 'PO01 saved but not switched on: still none');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'PO setup: 901 switches it on');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'pay_online', 'true'::jsonb, 'PO01 now the bill offers Pay online');

-- ---------------------------------------------------------------- PO02 (C, D, F): who may start a try, with what
SELECT atk.refused(atk.anon(), pg_temp.start('full'), '42501', 'PO02 a visitor');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.start('full'), 'NO_PERMISSION', 'PO02 a staff login');
SELECT atk.refused(atk.cust(atk.c(3)), pg_temp.start('full'), 'NOT_SEATED', 'PO02 (A) a customer seated at another place, not this one');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(NULL, 901, 'full', NULL)$$, 'INVALID_VALUE', 'PO02 no request key');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('everything'), 'INVALID_VALUE', 'PO02 an unknown choice');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('custom', 0), 'NEGATIVE_VALUE', 'PO02 a custom amount of 0');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('custom', -500), 'NEGATIVE_VALUE', 'PO02 a negative custom amount');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('custom'), 'NEGATIVE_VALUE', 'PO02 custom without an amount');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('custom', 100.5), 'AMOUNT_DECIMALS', 'PO02 dinars have no decimals');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('custom', 48001), 'OVERPAY', 'PO02 more than is left');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901), 0::bigint, 'PO02 every refusal saved nothing');

-- ---------------------------------------------------------------- PO03 (R): Pay mine, and a "Try again"
SELECT gen_random_uuid() AS k1 \gset
SELECT atk.val(atk.cust(atk.c(1)), format('SELECT public.start_online_payment(%L, 901, %L, NULL)', :'k1', 'mine')) AS t1 \gset
SELECT is((:'t1'::jsonb ->> 'amount')::numeric, 30000::numeric, 'PO03 Pay mine: c1''s two dishes, 30,000, worked out by the database');
SELECT is(:'t1'::jsonb ->> 'slug', 'atk-rest', 'PO03 with the place''s link name, for the way back from ZainCash');
SELECT is(atk.val(atk.cust(atk.c(1)), format('SELECT public.start_online_payment(%L, 901, %L, NULL)', :'k1', 'mine')) ->> 'id',
  :'t1'::jsonb ->> 'id', 'PO03 a "Try again" with the same tap gives the same try');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901), 1::bigint, 'PO03 one try');
SELECT is((SELECT row(status, id_customer = atk.c(1), id_reservation)::text FROM public.customer_online_payment WHERE id = (:'t1'::jsonb ->> 'id')::bigint),
  row('pending', true, 5000)::text, 'PO03 pending, c1''s, on bill 5000');

-- ---------------------------------------------------------------- PO04: tries waiting at ZainCash are counted
SELECT atk.val(atk.cust(atk.c(5)), pg_temp.start('full')) AS t5 \gset
SELECT is((:'t5'::jsonb ->> 'amount')::numeric, 18000::numeric, 'PO04 c5''s Pay full is what no one is paying already: 48,000 - 30,000');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('full'), 'PAYMENT_WAITING', 'PO04 nothing more can be started while both wait');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.start('custom', 1), 'PAYMENT_WAITING', 'PO04 not even 1 dinar');

-- ---------------------------------------------------------------- PO05 (C, E): only the cloud function finishes a try
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id'), '42501',
  'PO05 the customer cannot mark their own try paid');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_online_payment_ref(901, %s, %L)', :'t1'::jsonb ->> 'id', 'x'), '42501',
  'PO05 nor the owner');
SELECT is(atk.run(atk.cust(atk.c(1)), x), '42501', 'PO05 no login writes the table: ' || x) FROM unnest(ARRAY[
  format('UPDATE public.customer_online_payment SET status = %L WHERE id = %s', 'paid', :'t1'::jsonb ->> 'id'),
  'SELECT count(*) FROM public.customer_online_payment']) x;
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id')), 'INVALID_VALUE',
  'PO05 a try ZainCash never gave an id to cannot be paid');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :'t1'::jsonb ->> 'id', '')), 'INVALID_VALUE', 'PO05 an empty id');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(902, %s, %L)', :'t1'::jsonb ->> 'id', 'zc-1')), 'NOT_FOUND', 'PO05 (A) another business''s');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :'t1'::jsonb ->> 'id', 'zc-1')), 'ok', 'PO05 ZainCash''s id kept');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :'t1'::jsonb ->> 'id', 'zc-2')), 'INVALID_VALUE', 'PO05 never replaced');

-- ---------------------------------------------------------------- PO06 (R): paid, once, as a card payment on the bill
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id')), 'ok', 'PO06 ZainCash says SUCCESS');
SELECT is(pg_temp.left5000(), 18000::numeric, 'PO06 the bill has 30,000 more paid');
SELECT is((SELECT row(t.type, t.payment_method, t.amount, t.id_staff IS NULL, t.note)::text FROM public.reservation_transaction t
            JOIN public.customer_online_payment p ON p.id_business = t.id_business AND p.id_reservation_transaction = t.id
           WHERE p.id = (:'t1'::jsonb ->> 'id')::bigint), row('payment', 'card', 30000.000, true, 'ZainCash · online payment ' || (:'t1'::jsonb ->> 'id'))::text,
  'PO06 a card payment of 30,000, by no staff member, noted with ZainCash and the try (0302)');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id')), 'ok', 'PO06 told again');
SELECT is(pg_temp.left5000(), 18000::numeric, 'PO06 nothing paid twice');
SELECT is((SELECT (o ->> 'status') || ' ' || (o ->> 'amount')::numeric::int FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'online') o),
  'paid 30000', 'PO06 c1 sees it paid on the Bill tab');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') -> 'online'), 1, 'PO06 c5 sees only their own try');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('mine'), 'PAYMENT_WAITING', 'PO06 c1''s dishes are paid; c5''s try still waits on the rest');

-- ---------------------------------------------------------------- PO07: a failed try frees what it held
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', :'t5'::jsonb ->> 'id', 'FAILED')), 'ok', 'PO07 ZainCash says FAILED');
SELECT is((SELECT row(status, failure_reason, paid_at IS NULL)::text FROM public.customer_online_payment WHERE id = (:'t5'::jsonb ->> 'id')::bigint),
  row('failed', 'FAILED', true)::text, 'PO07 failed, with ZainCash''s reason');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t5'::jsonb ->> 'id')), 'ok', 'PO07 a late SUCCESS for a failed try');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = (:'t5'::jsonb ->> 'id')::bigint), 'failed', 'PO07 changes nothing');
SELECT is(pg_temp.left5000(), 18000::numeric, 'PO07 and pays nothing');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('mine'), 'NOTHING_TO_PAY', 'PO07 c1''s own dishes are paid');
SELECT is((atk.val(atk.cust(atk.c(5)), pg_temp.start('custom', 5000)) ->> 'amount')::numeric, 5000::numeric, 'PO07 c5 pays 5,000 of their choice');
SELECT is((atk.val(atk.cust(atk.c(1)), pg_temp.start('full')) ->> 'amount')::numeric, 13000::numeric, 'PO07 c1 pays the rest: 18,000 - 5,000 waiting');
SELECT is(pg_temp.pay($$SELECT public.finish_online_payment(901, 424242, true, NULL)$$), 'NOT_FOUND', 'PO07 a try that does not exist');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(902, %s, true, NULL)', :'t5'::jsonb ->> 'id')), 'NOT_FOUND', 'PO07 (A) not in another business');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, NULL, NULL)', :'t5'::jsonb ->> 'id')), 'INVALID_VALUE', 'PO07 no answer');

-- ---------------------------------------------------------------- PO08: the customer reads only their own try
SELECT is(atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :'t1'::jsonb ->> 'id')) ->> 'provider_ref', 'zc-1',
  'PO08 c1 reads their own try, with ZainCash''s id, for the check on the way back');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.my_online_payment(901, %s)', :'t1'::jsonb ->> 'id'), 'NOT_FOUND', 'PO08 c5 cannot read c1''s');
SELECT atk.refused(atk.anon(), format('SELECT public.my_online_payment(901, %s)', :'t1'::jsonb ->> 'id'), '42501', 'PO08 a visitor cannot');

-- ---------------------------------------------------------------- PO09 (M): a business on its shop PC gets it from there
SELECT gen_random_uuid() AS k9 \gset
UPDATE public.customer_online_payment SET status = 'failed', failure_reason = 'test' WHERE id_business = 901 AND status = 'pending';
SELECT atk.val(atk.cust(atk.c(5)), format('SELECT public.start_online_payment(%L, 901, %L, 1000)', :'k9', 'custom')) AS t9 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :'t9'::jsonb ->> 'id', 'zc-9')), 'ok', 'PO09 setup: ZainCash''s id');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SET LOCAL app.origin = '';   -- as on hosted Supabase
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t9'::jsonb ->> 'id')), 'ok', 'PO09 paid while 901 works on its shop PC');
SELECT is((SELECT row(status, id_reservation_transaction IS NULL)::text FROM public.customer_online_payment WHERE id = (:'t9'::jsonb ->> 'id')::bigint),
  row('paid', true)::text, 'PO09 kept paid on the cloud, for the shop PC to put on its bill');
SELECT is(pg_temp.left5000(), 18000::numeric, 'PO09 the cloud''s copy of the bill is not written (the shop PC owns it)');
SET LOCAL app.origin = 'cloud';
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

-- ---------------------------------------------------------------- PO11 (R, A, F): a tap's key gives back its own try only (0314)
-- the same key with another choice, amount, provider or place is refused and saves nothing; before, a "Try again" with another
-- provider got the first try back, and the cloud function started it with the new provider while the try named the old
UPDATE public.customer_online_payment SET status = 'failed', failure_reason = 'test' WHERE id_business = 901 AND status = 'pending';
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'qicard', '{"terminal_id":"237984","username":"paymentgatewaytest"}', 'word')), 'ok',
  'PO11 setup: 901 saves Qi Card');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('qicard', true)$$, 'PO11 setup: and switches it on');
SELECT gen_random_uuid() AS k11 \gset
CREATE FUNCTION pg_temp.tap(p_key uuid, p_b bigint, p_choice text, p_amount numeric, p_provider text) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.start_online_payment(%L, %s, %L, %s, %L)', p_key, p_b, p_choice, COALESCE(p_amount::text, 'NULL'), p_provider) $f$;
SELECT (atk.val(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'zaincash')) ->> 'id')::bigint AS t11 \gset
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901 AND status = 'pending'), 1::bigint, 'PO11 c5''s first tap: one try');
SELECT is((atk.val(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'zaincash')) ->> 'id')::bigint, :t11::bigint,
  'PO11 "Try again" with the same: the same try');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'qicard'), 'REQUEST_KEY_REUSED', 'PO11 the same tap with Qi Card instead');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 2000, 'zaincash'), 'REQUEST_KEY_REUSED', 'PO11 the same tap with another amount');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'full', NULL, 'zaincash'), 'REQUEST_KEY_REUSED', 'PO11 the same tap with another choice');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'zaincash'), 'REQUEST_KEY_REUSED', 'PO11 another customer with the same key');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 902, 'custom', 1000, 'zaincash'), 'REQUEST_KEY_REUSED',
  'PO11 (A) the same key at another place: never this place''s try back');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901 AND status = 'pending'), 1::bigint, 'PO11 every refusal saved nothing');
-- a try made before 0314 (or over 2 days ago) has no request_key row: its key gives it back only at the same place, with the
-- same provider
DELETE FROM public.request_key WHERE id_business = 901 AND request_key = :'k11'::uuid;
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'qicard'), 'REQUEST_KEY_REUSED', 'PO11 an older try''s key with another provider');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 902, 'custom', 1000, 'zaincash'), 'REQUEST_KEY_REUSED', 'PO11 (A) an older try''s key at another place');
SELECT is((atk.val(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'zaincash')) ->> 'id')::bigint, :t11::bigint,
  'PO11 an older try''s key, same place and provider: the same try');
SELECT is((atk.val(atk.cust(atk.c(5)), pg_temp.tap(:'k11', 901, 'custom', 1000, 'zaincash')) ->> 'id')::bigint, :t11::bigint,
  'PO11 and again, now from its request_key row');

-- ---------------------------------------------------------------- PO12 (R, E, M): a try without its page holds the bill a minute (0317)
-- before, a try whose start broke before the provider's page (a database error) held the table for 15 minutes with nobody
-- paying, and a move waited for it; and a page given after that minute would let two people pay the same money
UPDATE public.customer_online_payment SET status = 'failed', failure_reason = 'test' WHERE id_business = 901 AND status = 'pending';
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
-- a try made n seconds ago (time cannot pass in a test: the start is moved back, a test setup step)
CREATE FUNCTION pg_temp.made_ago(p_id bigint, p_secs int) RETURNS void LANGUAGE sql AS
  $f$ UPDATE public.customer_online_payment SET created_at = now() - make_interval(secs => p_secs) WHERE id_business = 901 AND id = p_id $f$;
SELECT pg_temp.left5000() AS left12 \gset
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start('full')) ->> 'id')::bigint AS t12 \gset
SELECT is((SELECT amount FROM public.customer_online_payment WHERE id = :t12), :left12::numeric, 'PO12 c1 taps Pay full: all that is left');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.start('full'), 'PAYMENT_WAITING', 'PO12 while c1''s start runs (no page yet), c5 waits');
SELECT is(public.fn_online_payments_waiting(901), 1, 'PO12 (M) and a move waits for it');
SELECT pg_temp.made_ago(:t12, 61);
SELECT is(public.fn_online_payments_waiting(901), 0, 'PO12 (M) a minute with no page: a move no longer waits (before 0317: 15 minutes)');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t12, 'zc-late')), 'PAYMENT_TRY_FAILED',
  'PO12 (R) the provider''s id comes after that minute: no page for c1');
SELECT is((SELECT row(status, provider_ref)::text FROM public.customer_online_payment WHERE id = :t12), row('pending', NULL::text)::text,
  'PO12 refused, nothing saved (the try is left as it is: only the provider''s answer ends one)');
SELECT is(pg_temp.direct(format('UPDATE public.customer_online_payment SET provider_ref = %L WHERE id_business = 901 AND id = %s', 'zc-late', :t12)),
  'PAYMENT_TRY_FAILED', 'PO12 (E) the id written straight into the table, past set_online_payment_ref: refused by the table');
SELECT (atk.val(atk.cust(atk.c(5)), pg_temp.start('full')) ->> 'id')::bigint AS t13 \gset
SELECT is((SELECT amount FROM public.customer_online_payment WHERE id = :t13), :left12::numeric,
  'PO12 c5 pays all that is left now (before 0317: 14 more minutes of "someone at your table is paying")');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t13, 'zc-13')), 'ok', 'PO12 c5''s page within the minute');
SELECT pg_temp.made_ago(:t13, 14 * 60);
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start('full'), 'PAYMENT_WAITING', 'PO12 with its page, a try holds the bill 15 minutes, as before');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.start('custom', 1), 'PAYMENT_WAITING', 'PO12 not even 1 dinar more');
SELECT is(public.fn_online_payments_waiting(901), 1, 'PO12 (M) and a move waits for it');
SELECT pg_temp.made_ago(:t13, 15 * 60 + 1);
SELECT is(public.fn_online_payments_waiting(901), 0, 'PO12 (M) after 15 minutes it holds nothing');

-- ---------------------------------------------------------------- PO10: guards
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('fasolya_payments', p.oid, 'EXECUTE')
              AND NOT has_function_privilege('public', p.oid, 'EXECUTE')),
  'finish_online_payment, list_waiting_online_payments, record_payment_gateway_test, release_waiting_online_payments, save_payment_gateway, set_online_payment_ref',
  'PO10 guard: fasolya_payments calls only these six (0302: the payment sweep''s list; 0369: what it gives back)');
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server']) r,
                unnest(ARRAY['public.finish_online_payment(bigint,bigint,boolean,text)', 'public.set_online_payment_ref(bigint,bigint,text)',
                             'public.list_waiting_online_payments()', 'public.release_waiting_online_payments(jsonb)']) f
            WHERE has_function_privilege(r, f::regprocedure, 'EXECUTE')), 0::bigint, 'PO10 guard: no login role can call the four');
-- how long a waiting try holds its bill is written once (fn_online_payment_holds, 0317), so a new count cannot keep 15 minutes
-- for a try that never got its page
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.prosrc ~ 'customer_online_payment' AND p.prosrc ~* 'interval\s+''15 minutes'''), NULL,
  'PO10 guard: no function counts waiting tries by its own 15 minutes');
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.customer_online_payment'::regclass
            AND tgname = 'trg_online_payment_ref_in_time' AND tgenabled <> 'D'), 1::bigint, 'PO10 guard: the table''s own minute is on');
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server', 'fasolya_payments']) r
            WHERE has_function_privilege(r, 'public.fn_online_payment_holds(text,timestamptz)', 'EXECUTE')), 0::bigint,
  'PO10 guard: the rule itself is never called by a login');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/94_fastpay.sql — FastPay (0299, ONLINE PAYMENT GATEWAY RULE): a third provider beside ZainCash. Its account
-- takes exactly {store_id}; the customer pays with the way they chose, only one the owner switched on; the bill lists the ways
-- switched on; a try says which provider it is paid with. c1 and c5 sit at 901's bill 5000 (as 92_pay_online.sql).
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
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'FP setup: c5 joins c1''s table');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'FP setup: c1 orders two dishes');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":1}]', 'on_site', NULL, NULL)$$,
  'FP setup: c5 orders a dish and a cola');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'FP setup: 901 accepts c1''s');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'FP setup: 901 accepts c5''s');
SELECT is(pg_temp.left5000(), 48000::numeric, 'FP setup: 48,000 left on the bill');
CREATE FUNCTION pg_temp.startp(p_provider text) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, NULL, %L)', 'mine', p_provider) $f$;
CREATE FUNCTION pg_temp.save(p_provider text, p_settings text) RETURNS text LANGUAGE sql AS
  $f$ SELECT pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
       (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), p_provider, p_settings, 'word')) $f$;

-- FP01 (F): FastPay's settings, exactly {store_id} of the right shape, held by the function and by the table
SELECT is(public.fn_payment_gateway_settings_ok('fastpay', '{"store_id":"749347_291"}'), true, 'FP01 a store id');
SELECT is(public.fn_payment_gateway_settings_ok('fastpay', '{"store_id":"ab"}'), false, 'FP01 too short');
SELECT is(public.fn_payment_gateway_settings_ok('fastpay', '{"store_id":"749 347"}'), false, 'FP01 a space');
SELECT is(public.fn_payment_gateway_settings_ok('fastpay', '{"store_id":"749347_291","client_id":"758055f4a8044779"}'), false, 'FP01 an extra key');
SELECT is(public.fn_payment_gateway_settings_ok('fastpay', '{"client_id":"758055f4a8044779"}'), false, 'FP01 ZainCash''s key under FastPay');
SELECT is(public.fn_payment_gateway_settings_ok('paypal', '{"store_id":"749347_291"}'), false, 'FP01 an unknown provider');
SELECT is(pg_temp.save('fastpay', '{"store_id":"x"}'), 'INVALID_VALUE', 'FP01 save refuses a bad store id');
SELECT throws_ok(format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
  VALUES (901, 'paypal', '{"store_id":"749347_291"}', gen_random_uuid(), 'word', %s)$$, (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin)), '23514', NULL, 'FP01 (E) an unknown provider straight into the table');

-- FP02: the owner's door knows FastPay; the customer cannot use it before it is saved and switched on
SELECT is(atk.val(atk.owner_email(901), $$SELECT public.payment_gateway_owner('fastpay')$$) ->> 'id_business', '901', 'FP02 the owner may set FastPay');
SELECT atk.refused(atk.owner_email(901), $$SELECT public.payment_gateway_owner('paypal')$$, 'INVALID_VALUE', 'FP02 an unknown provider');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.startp('fastpay'), 'PAYMENTS_OFF', 'FP02 FastPay not saved');
SELECT is(pg_temp.save('fastpay', '{"store_id":"749347_291"}'), 'ok', 'FP setup: 901 saves FastPay');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.startp('fastpay'), 'PAYMENTS_OFF', 'FP02 saved but not switched on');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('fastpay', true)$$, 'FP setup: 901 switches FastPay on');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.startp('zaincash'), 'PAYMENTS_OFF', 'FP02 ZainCash, not switched on, still refused');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.startp('cash'), 'PAYMENTS_OFF', 'FP02 a way that is no provider');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'pay_methods', '["fastpay"]'::jsonb, 'FP02 the bill offers only FastPay');

-- FP03: paying with FastPay; the try says so; with ZainCash on too, the bill lists both
SELECT atk.allowed(atk.cust(atk.c(1)), pg_temp.startp('fastpay'), 'FP03 allowed: c1 pays their own dishes with FastPay');
SELECT is((SELECT g.provider::text FROM public.customer_online_payment p JOIN public.business_payment_gateway g
            ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway WHERE p.id_business = 901 AND p.id_customer = atk.c(1)
          ORDER BY p.id DESC LIMIT 1), 'fastpay', 'FP03 the try is on the FastPay account');
SELECT is(atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)',
  (SELECT id FROM public.customer_online_payment WHERE id_business = 901 AND id_customer = atk.c(1) ORDER BY id DESC LIMIT 1))) ->> 'provider', 'fastpay',
  'FP03 the cloud function learns the try is FastPay''s');
SELECT is(pg_temp.save('zaincash', '{"client_id":"758055f4a8044779"}'), 'ok', 'FP setup: 901 saves ZainCash too');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'FP setup: and switches it on');
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') -> 'pay_methods', '["zaincash", "fastpay"]'::jsonb, 'FP03 both ways offered');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'mine', NULL)$$, 'FP03 an app from before FastPay: ZainCash');
-- FP04: Qi Card offered too, once saved and switched on
SELECT is(pg_temp.save('qicard', '{"terminal_id":"237984","username":"paymentgatewaytest"}'), 'ok', 'FP setup: 901 saves Qi Card');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('qicard', true)$$, 'FP setup: and switches it on');
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT public.get_my_bill(901)') -> 'pay_methods', '["zaincash", "qicard", "fastpay"]'::jsonb, 'FP04 three ways offered');

-- FP05: each payment on the bill names its own provider (0302: every one was noted "ZainCash", sending the owner to the wrong statement)
SELECT (SELECT id FROM public.customer_online_payment WHERE id_business = 901 AND id_customer = atk.c(1) ORDER BY id DESC LIMIT 1) AS fp \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :fp, 'fp-5')), 'ok', 'FP setup: FastPay started c1''s try');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :fp, 'Success')), 'ok', 'FP setup: FastPay says paid');
SELECT (atk.val(atk.cust(atk.c(5)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000, 'qicard')$$) ->> 'id')::bigint AS qi \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :qi, 'qi-5')), 'ok', 'FP setup: Qi Card started c5''s 1,000');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :qi, 'SUCCESS')), 'ok', 'FP setup: Qi Card says paid');
SELECT is((SELECT t.note FROM public.reservation_transaction t JOIN public.customer_online_payment p
            ON p.id_business = t.id_business AND p.id_reservation_transaction = t.id WHERE p.id = v.id), v.note, 'FP05 noted ' || v.note)
  FROM (VALUES (:fp, 'FastPay · online payment ' || :fp), (:qi, 'Qi Card · online payment ' || :qi)) v(id, note);

-- FP06 (F, E): Qi Card's terminal and username in plain English letters, digits and signs only (0315): a header and a Basic
-- login carry nothing else, so ٢٣٧٩٨٤ never reached Qi Card and the owner read "the provider did not answer" forever
SELECT is(public.fn_payment_gateway_settings_ok('qicard', '{"terminal_id":"237984","username":"payment gateway-test_1@x"}'), true,
  'FP06 letters, digits, a space and signs');
SELECT is(public.fn_payment_gateway_settings_ok('qicard', v.s::jsonb), false, 'FP06 refused: ' || v.why)
  FROM (VALUES ('{"terminal_id":"٢٣٧٩٨٤","username":"paymentgatewaytest"}', 'Arabic digits'),
               ('{"terminal_id":"۲۳۷۹۸۴","username":"paymentgatewaytest"}', 'Persian digits'),
               ('{"terminal_id":"237984","username":"ريفا"}', 'Arabic letters'),
               ('{"terminal_id":"237984","username":"rivé"}', 'a Latin-1 letter'),
               ('{"terminal_id":"237984","username":"riva\t"}', 'a control character')) v(s, why);
SELECT is(pg_temp.save('qicard', '{"terminal_id":"٢٣٧٩٨٤","username":"paymentgatewaytest"}'), 'INVALID_VALUE', 'FP06 save refuses Arabic digits');
SELECT is((SELECT settings ->> 'terminal_id' FROM public.business_payment_gateway WHERE id_business = 901 AND provider = 'qicard'), '237984',
  'FP06 and the saved account is unchanged');
SELECT throws_ok($$UPDATE public.business_payment_gateway SET settings = '{"terminal_id":"٢٣٧٩٨٤","username":"paymentgatewaytest"}'
  WHERE id_business = 901 AND provider = 'qicard'$$, '23514', NULL, 'FP06 (E) Arabic digits straight into the table, past the function');

SELECT * FROM finish();
ROLLBACK;

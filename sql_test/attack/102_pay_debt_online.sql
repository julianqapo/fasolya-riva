-- sql_test/attack/102_pay_debt_online.sql — ONLINE PAYMENT GATEWAY RULE point 12 (0318, 0319, cloud; owner 2026-12-13): a
-- customer pays a debt a place put on their app account online, from the app's Debts. Restaurant 901: bill 5000 (table 5, a cola
-- of 1,500) with c1 seated; 500 is paid in cash and 1,000 goes on c1 after c1 confirmed it (DEBT CONFIRMED FIRST). Only that
-- customer, only a confirmed debt, only while 901 takes payments online; the database works out what is owed and counts the
-- tries on their way, so a debt is never paid twice; a paid try becomes a card debt payment on the debt (never a payment on the
-- closed bill); one bigger than what is still owed (the cashier took cash meanwhile) goes on no row and Corrections lists it.
-- Before 0319 none of this existed: a debt was paid only at the cashier.
-- Categories A (another customer, another business), C (permission), D (anonymous), E (direct writes), F (bad values), M (modes),
-- R (retry).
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
-- a debt's try: the business, the debt, the amount (NULL: all), the provider
CREATE FUNCTION pg_temp.start(p_biz int, p_debt bigint, p_amount numeric DEFAULT NULL, p_provider text DEFAULT 'zaincash') RETURNS text
  LANGUAGE sql AS $f$ SELECT format('SELECT public.start_debt_payment(gen_random_uuid(), %s, %s, %s, %L)', p_biz, p_debt,
    COALESCE(p_amount::text, 'NULL'), p_provider) $f$;
-- ZainCash's id kept, then its answer
CREATE FUNCTION pg_temp.answer(p_try bigint, p_paid boolean) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', p_try, 'zc-pd-' || p_try))
    || '/' || pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, %L, NULL)', p_try, p_paid)) $f$;
CREATE FUNCTION pg_temp.owed(p_who uuid) RETURNS numeric LANGUAGE sql AS
  $f$ SELECT (atk.val(atk.cust(p_who), 'SELECT public.list_my_debts()') -> 0 ->> 'still_owed')::numeric $f$;

-- ── a real dinner: 500 cash, 1,000 on c1 after c1 confirmed it ──
SELECT id AS j1 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = 5000 AND NOT is_discharged \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 500, 5000, 'cash')$$, 'PD setup: 500 cash');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1000)', :j1)) ->> 'id')::bigint AS r1 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'PD setup: c1 confirms 1,000');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000}]')$$, :r1),
  'PD setup: the bill closes, 1,000 on c1');
SELECT id AS b1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT (atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 ->> 'id')::bigint AS d1 \gset
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 ->> 'status', 'confirmed', 'PD setup: c1''s debt is confirmed');
SELECT is(pg_temp.owed(atk.c(1)), 1000::numeric, 'PD setup: 1,000 owed');

-- ---------------------------------------------------------------- PD01: not before 901 takes payments online
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 -> 'pay_methods', '[]'::jsonb, 'PD01 no way to pay online listed');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1), 'PAYMENTS_OFF', 'PD01 no ZainCash account: no Pay');
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'PD setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'PD setup: 901 switches it on');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 -> 'pay_methods', '["zaincash"]'::jsonb, 'PD01 now ZainCash is listed');

-- ---------------------------------------------------------------- PD02 (A, C, D, F): who may pay which debt, with what
SELECT atk.refused(atk.anon(), pg_temp.start(901, :d1), '42501', 'PD02 a visitor');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.start(901, :d1), 'NO_PERMISSION', 'PD02 a staff login');
SELECT atk.refused(atk.owner(901), pg_temp.start(901, :d1), 'NO_PERMISSION', 'PD02 the owner');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.start(901, :d1), 'NOT_FOUND', 'PD02 (A) another customer, for c1''s debt');
SELECT atk.refused(atk.cust(atk.c(3)), pg_temp.start(901, :d1), 'NOT_FOUND', 'PD02 (A) a customer of another place');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(902, :d1), 'NOT_FOUND', 'PD02 (A) c1''s debt under another business''s name');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, 999999), 'NOT_FOUND', 'PD02 (F) no such debt');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(NULL, 901, %s)', :d1), 'INVALID_VALUE', 'PD02 (F) no request key');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1, a), c, 'PD02 (F) a part of ' || a)
  FROM (VALUES (0::numeric, 'NEGATIVE_VALUE'), (-500, 'NEGATIVE_VALUE'), (100.5, 'AMOUNT_DECIMALS'), (1001, 'OVERPAY'),
               (1e20, 'NUMBER_TOO_BIG')) v(a, c);
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1, NULL, 'paypal'), 'PAYMENTS_OFF', 'PD02 (F) a provider 901 does not take');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1, NULL, 'qicard'), 'PAYMENTS_OFF', 'PD02 a provider 901 did not switch on');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901), 0::bigint, 'PD02 every refusal saved nothing');

-- ---------------------------------------------------------------- PD03: only a confirmed debt (DEBT CONFIRMATION RULE)
-- c2's debt on bill 5001 comes from a shop PC on an older version (as 21_debt_confirmation.sql): c2 has not answered it yet
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c2'))) ->> 'id') AS b2 \gset
ALTER TABLE public.reservation_transaction DISABLE TRIGGER trg_reservation_transaction_debt_join;
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
  id_business_customer, id_staff) VALUES (901, 5001, 5000, 1, 'debt', 1500, 1500, :b2, 5003);
ALTER TABLE public.reservation_transaction ENABLE TRIGGER trg_reservation_transaction_debt_join;
SELECT id AS d2 FROM public.debt_confirmation WHERE id_business = 901 AND id_customer = atk.c(2) \gset
SELECT atk.refused(atk.cust(atk.c(2)), pg_temp.start(901, :d2), 'DEBT_NOT_CONFIRMED', 'PD03 not answered yet: confirm it first');
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_debt(901, %s, false)', :d2), 'PD setup: c2 denies it');
SELECT atk.refused(atk.cust(atk.c(2)), pg_temp.start(901, :d2), 'DEBT_NOT_CONFIRMED', 'PD03 denied: not c2''s to pay');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901), 0::bigint, 'PD03 nothing saved');

-- ---------------------------------------------------------------- PD04 (R): a part, and a "Try again"
SELECT gen_random_uuid() AS k1 \gset
SELECT atk.val(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(%L, 901, %s, 400)', :'k1', :d1)) AS t1 \gset
SELECT is((:'t1'::jsonb ->> 'amount')::numeric, 400::numeric, 'PD04 a part: 400');
SELECT is(:'t1'::jsonb - 'id', jsonb_build_object('amount', 400, 'slug', 'atk-rest', 'id_reservation', 5000), 'PD04 with the place''s link and the debt''s bill');
SELECT is(atk.val(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(%L, 901, %s, 400)', :'k1', :d1)) ->> 'id', :'t1'::jsonb ->> 'id',
  'PD04 a "Try again" with the same tap gives the same try');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(%L, 901, %s, 300)', :'k1', :d1), 'REQUEST_KEY_REUSED',
  'PD04 the same tap with another amount');
SELECT is((SELECT row(status, id_customer = atk.c(1), id_reservation, id_business_customer = :b1)::text FROM public.customer_online_payment
            WHERE id = (:'t1'::jsonb ->> 'id')::bigint), row('pending', true, 5000, true)::text, 'PD04 pending, c1''s, on the debt of bill 5000');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id_business = 901), 1::bigint, 'PD04 one try');
-- a key already on a bill's try at another place is never a second try (the table's UNIQUE would refuse it without a code)
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(%L, 902, %s)', :'k1', :d1), 'REQUEST_KEY_REUSED',
  'PD04 (A) the same tap at another place');

-- ---------------------------------------------------------------- PD05: tries on their way are counted, never paid twice
SELECT atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :d1)) AS t2 \gset
SELECT is((:'t2'::jsonb ->> 'amount')::numeric, 600::numeric, 'PD05 "all" is what no try is paying already: 1,000 - 400');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1), 'PAYMENT_WAITING', 'PD05 nothing more while both wait');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1, 1), 'PAYMENT_WAITING', 'PD05 not even 1 dinar');

-- ---------------------------------------------------------------- PD06 (C, E): only the cloud function finishes a try
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id'), '42501',
  'PD06 c1 cannot mark their own try paid');
SELECT is(atk.run(atk.cust(atk.c(1)), x), '42501', 'PD06 no login writes the table: ' || x) FROM unnest(ARRAY[
  format('UPDATE public.customer_online_payment SET id_business_customer = NULL WHERE id = %s', :'t1'::jsonb ->> 'id'),
  'SELECT count(*) FROM public.customer_online_payment']) x;
SELECT is(atk.run(atk.cust(atk.c(1)), 'SELECT public.fn_take_online_debt_payment(901, 5000, ' || :b1 || ', 1000, 5000, NULL)'), '42501',
  'PD06 nor puts money on a debt itself');
-- (E) a try written straight into the table naming a customer of another business: the foreign key refuses it
SELECT throws_ok(format($$INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway,
  amount, id_currency, id_business_customer) SELECT 901, 5000, %L, id, 100, 5000, 999999 FROM public.business_payment_gateway WHERE id_business = 901$$, atk.c(1)),
  '23503', NULL, 'PD06 (E) a debt''s customer not of this business');

-- ---------------------------------------------------------------- PD07 (R): paid, once, as a card debt payment on the debt
SELECT is(pg_temp.answer((:'t1'::jsonb ->> 'id')::bigint, true), 'ok/ok', 'PD07 ZainCash says SUCCESS for the 400');
SELECT is((SELECT row(t.type, t.payment_method, t.amount, t.id_business_customer = :b1, t.id_staff IS NULL, t.note)::text
             FROM public.reservation_transaction t JOIN public.customer_online_payment p ON p.id_business = t.id_business AND p.id_reservation_transaction = t.id
            WHERE p.id = (:'t1'::jsonb ->> 'id')::bigint),
  row('debt_payment', 'card', 400.000, true, true, 'ZainCash · online payment ' || (:'t1'::jsonb ->> 'id'))::text,
  'PD07 a card debt payment of 400 on c1, by no staff member, noted with ZainCash and the try');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :b1), 600.000, 'PD07 c1''s debt went down to 600');
SELECT is(pg_temp.owed(atk.c(1)), 600::numeric, 'PD07 the app shows 600 still owed');
SELECT is((SELECT paid - final_total FROM public.reservation WHERE id_business = 901 AND id = 5000), 0.000, 'PD07 the closed bill still balances');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, NULL)', :'t1'::jsonb ->> 'id')), 'ok', 'PD07 told again');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5000 AND type = 'debt_payment'), 1::bigint,
  'PD07 never paid twice');

-- ---------------------------------------------------------------- PD08: a failed try frees what it held
SELECT is(pg_temp.answer((:'t2'::jsonb ->> 'id')::bigint, false), 'ok/ok', 'PD08 ZainCash says FAILED for the 600');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :b1), 600.000, 'PD08 nothing paid');
SELECT atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :d1)) AS t3 \gset
SELECT is((:'t3'::jsonb ->> 'amount')::numeric, 600::numeric, 'PD08 all of the 600 can be paid again');

-- ---------------------------------------------------------------- PD09: the cashier took cash meanwhile: recorded as 'overpayment' on the debt's bill (0425)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), %s, 5000, 600, 5000, 'cash')$$, :b1),
  'PD setup: c1 pays the 600 in cash at the counter while on ZainCash''s page');
SELECT is(pg_temp.answer((:'t3'::jsonb ->> 'id')::bigint, true), 'ok/ok', 'PD09 ZainCash says SUCCESS for the 600 too');
SELECT is((SELECT row(t.type, t.payment_method, t.amount, t.id_reservation)::text
             FROM public.customer_online_payment p
             JOIN public.reservation_transaction t ON t.id_business = p.id_business AND t.id = p.id_reservation_transaction
            WHERE p.id = (:'t3'::jsonb ->> 'id')::bigint),
  row('overpayment', 'card', 600.000, 5000::bigint)::text, 'PD09 recorded on the debt''s reservation as overpayment (0425)');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :b1), 0.000, 'PD09 c1 owes nothing, never less than nothing');
SELECT is((SELECT (e ->> 'overpaid')::numeric FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), 'SELECT public.list_overpaid_bills()')) e
            WHERE (e ->> 'id_reservation')::bigint = 5000),
  600::numeric, 'PD09 Corrections lists the 600 overpayment on bill 5000');
SELECT is((SELECT strpos(e ->> 'note', (SELECT name FROM public.business_customer WHERE id_business = 901 AND id = :b1)) > 0
             FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), 'SELECT public.list_overpaid_bills()')) e
            WHERE (e ->> 'id_reservation')::bigint = 5000),
  true, 'PD09 the overpayment note names the debt''s customer');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d1), 'NOTHING_TO_PAY', 'PD09 nothing left to pay');

-- ---------------------------------------------------------------- PD10 (M): a hybrid business: counted until the cloud sees it
SELECT atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), 5000, 'on_site')$$) ->> 'id_reservation' AS b9 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.join_reservation(901, %s, %L)', :b9,
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = :b9)), 'PD setup: c1 sits at a new bill');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5000,"quantity":1}]')$$, :b9),
  'PD setup: a cola of 1,500');
SELECT id AS j9 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = :b9 AND NOT is_discharged \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j9)) ->> 'id')::bigint AS r9 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r9), 'PD setup: c1 confirms 1,500');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debts => '[{"id_debt_request":%s,"amount":1500}]')$$, :b9, :r9),
  'PD setup: the new bill closes on c1');
SELECT (SELECT (e ->> 'id')::bigint FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()')) e
         WHERE (e ->> 'id_reservation')::bigint = :b9) AS d9 \gset
-- 200 of it paid while 901 works on the cloud: the cloud puts it on the debt at once
SELECT atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :d9, 200)) AS t8 \gset
SELECT is(pg_temp.answer((:'t8'::jsonb ->> 'id')::bigint, true), 'ok/ok', 'PD10 setup: 200 paid on the cloud, on the debt at once');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :d9, 1000)) AS t9 \gset
SELECT is(pg_temp.answer((:'t9'::jsonb ->> 'id')::bigint, true), 'ok/ok', 'PD10 1,000 paid while 901 works on its shop PC');
SELECT is((SELECT row(status, id_reservation_transaction IS NULL, taken_at IS NULL)::text FROM public.customer_online_payment
            WHERE id = (:'t9'::jsonb ->> 'id')::bigint), row('paid', true, true)::text, 'PD10 the cloud waits for the shop PC to put it on the debt');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_online_payments()') -> 0 -> 'id_business_customer',
  to_jsonb(:b1::bigint), 'PD10 the shop PC is told whose debt it pays');
SELECT is((atk.val(atk.cust(atk.c(1)), pg_temp.start(901, :d9)) ->> 'amount')::numeric, 300::numeric,
  'PD10 only 300 more can be paid: the 1,000 is on its way, though the cloud''s debt still says 1,300; the 200 paid on the cloud before the move counts once (before 0339: twice, 100)');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d9), 'PAYMENT_WAITING', 'PD10 and then nothing');
-- the shop PC put it on the debt; its row has not reached the cloud yet: still counted
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', (:'t9'::jsonb ->> 'id')::bigint, 'id_reservation_transaction', 987654)))) ->> 'marked', '1', 'PD10 the shop PC took it');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.start(901, :d9, 1), 'PAYMENT_WAITING', 'PD10 still on its way until the debt payment reaches the cloud');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

SELECT * FROM finish();
ROLLBACK;

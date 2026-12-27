-- sql_test/attack/73_several_on_the_tab.sql — SEVERAL ON THE TAB RULE (0253): several people at one table each take a part
-- of the bill on their tab when it closes (close_bill p_debts), and money given back comes off everyone on the tab, or only
-- whom staff chose (p_debts of refund_bill, return_items, correct_transaction), never paying out more than came in
-- (REFUND_MORE_THAN_PAID, held by the table too: trg_reservation_transaction_refund_cap).
-- Fails before 0253: close_bill took one person only, and money back looked only at the first person on the tab, so ST04
-- gave 500 cash for Omar's forgiven part.
-- Restaurant 901: open bills 5000 (c1 seated) and 5001, each one cola (1,500); business customer 5000 'Ahmed'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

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

-- ── bill 5001: 500 cash, then Ahmed 500 and Omar 500 on their tabs ──
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Omar')$$) ->> 'id')::bigint AS omar \gset
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Sami')$$) ->> 'id')::bigint AS sami \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5001, 500, 5000, 'cash')$$,
  'ST01 setup: 500 cash paid on bill 5001');

-- ST02 refused, nothing saved: every wrong shape of the list
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_debts => '[{"id_business_customer":5000,"amount":1000}]')$$),
  'INVALID_VALUE', 'ST02 the list only with the settle way split');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_id_business_customer => 5000,
    p_debts => '[{"id_business_customer":%s,"amount":1000}]')$$, :omar), 'INVALID_VALUE', 'ST02 the list and the one-person inputs together');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '{"id_business_customer":5000,"amount":1000}')$$,
  'INVALID_VALUE', 'ST02 not a list');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[]')$$,
  'INVALID_VALUE', 'ST02 an empty list');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => %L)$$,
    (SELECT jsonb_agg(jsonb_build_object('id_business_customer', 5000, 'amount', 1)) FROM generate_series(1, 51))), 'INVALID_VALUE', 'ST02 51 people');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"id_debt_request":1,"amount":1000}]')$$,
  'INVALID_VALUE', 'ST02 a customer and a request in one part');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"amount":1000}]')$$,
  'INVALID_VALUE', 'ST02 a part with nobody');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"name":"Ali","amount":1000}]')$$,
  'INVALID_VALUE', 'ST02 a name with a business customer');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":"1000"}]')$$,
  'INVALID_VALUE', 'ST02 an amount written as text');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":1000},{"id_business_customer":%s,"amount":0}]')$$, :omar),
  'INVALID_VALUE', 'ST02 a part of 0');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":1500},{"id_business_customer":%s,"amount":-500}]')$$, :omar),
  'NEGATIVE_VALUE', 'ST02 a negative part');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":500},{"id_business_customer":5000,"amount":500}]')$$,
  'INVALID_VALUE', 'ST02 the same person twice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":500},{"id_business_customer":%s,"amount":400}]')$$, :omar),
  'BILL_UNPAID', 'ST02 the parts do not make what is left');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":500},{"id_business_customer":999999,"amount":500}]')$$,
  'NOT_FOUND', 'ST02 a customer of no business (or of another)');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":500},{"id_business_customer":%s,"amount":500}]')$$, :omar),
  'NO_PERMISSION', 'ST02 a login without take_payment');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":1000},{"id_business_customer":%s,"amount":500}]')$$, :omar),
  'NOT_FOUND', 'ST02 another business names 901''s customers on its own bill 5001');

-- ST03 allowed: the bill closes with two people on its tab, each with their part
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_business_customer":5000,"amount":500},{"id_business_customer":%s,"amount":500}]', p_note => 'two on the tab')$$, :omar),
  'ST03 bill 5001 closes: 500 cash, Ahmed 500, Omar 500');
SELECT is((SELECT array_agg(id_business_customer ORDER BY id) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = 5001 AND type = 'debt'), ARRAY[5000, :omar]::bigint[], 'ST03 one debt row each, in the order staff added them');
SELECT is((SELECT array_agg(amount ORDER BY id) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = 5001 AND type = 'debt'), ARRAY[500, 500]::numeric[], 'ST03 500 each');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :omar), 500::numeric, 'ST03 Omar owes 500');

-- ST04 the review's bug: Omar's part is forgiven, then 1,000 goes back; it comes off Ahmed's tab and Omar's forgiven part,
-- and no cash leaves the drawer (before 0253: Ahmed's 500, then 500 cash for money Omar never paid)
SELECT atk.allowed(atk.owner(901), format($$SELECT public.write_off_debt(gen_random_uuid(), %s, 5001, 500, 'forgiven')$$, :omar),
  'ST04 setup: the owner forgives Omar''s 500');
SELECT atk.val(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5001, 1000, 'cash', 'cold food')$$) -> 'money_back' AS mb \gset
SELECT is((:'mb'::jsonb ->> 'debt')::numeric, 500::numeric, 'ST04 500 off Ahmed''s tab');
SELECT is((:'mb'::jsonb ->> 'forgiven')::numeric, 500::numeric, 'ST04 Omar''s forgiven 500 taken back');
SELECT is((:'mb'::jsonb ->> 'refund')::numeric, 0::numeric, 'ST04 no cash given back');
SELECT is((SELECT array_agg(debt ORDER BY id) FROM public.business_customer WHERE id_business = 901 AND id IN (5000, :omar)), ARRAY[0, 0]::numeric[],
  'ST04 Ahmed and Omar owe nothing');

-- ST06 a fix that leaves the bill paid above: money back passes the choice on (correct_transaction p_debts)
SELECT id AS pay FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5001 AND type = 'payment' AND NOT is_change
   AND id_reversed_transaction IS NULL ORDER BY id LIMIT 1 \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, 600, 'cash', 'typed wrong',
    '[{"id_business_customer":5000,"amount":100}]')$$, :pay), 'NOT_FOUND', 'ST06 Ahmed''s part was already given back: he is off this bill''s tab');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, 600, 'cash', 'typed wrong',
    '[{"id_business_customer":%s,"amount":100}]')$$, :pay, :sami), 'NOT_FOUND', 'ST06 Sami was never on this bill''s tab');
SELECT is((atk.val(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, 600, 'cash', 'typed wrong')$$, :pay))
  -> 'settled' ->> 'refund')::numeric, 100::numeric, 'ST06 allowed: 600 really paid, the 100 above goes back as cash');

-- ST05 staff choose nobody's tab: the rest is money, at most what came in (500 cash)
SELECT is((atk.val(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5001, 500, 'cash', 'still cold', '[]')$$) -> 'money_back' ->> 'refund')::numeric,
  500::numeric, 'ST05 allowed: the 500 cash paid goes back');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type,
    payment_method, amount, amount_in_base_currency, id_staff, note) VALUES
    (901, 5001, 5000, 1, 'refund', 'card', -1, 0, 5003, 'straight in'),
    (901, 5001, 5000, 1, 'write_off', NULL, 1, 0, 5003, 'balance it')$$),
  'REFUND_MORE_THAN_PAID', 'ST05 a refund written straight into the table, past every function, after all that came in went back');

-- ── bill 5000: two guests with the app each confirm their part ──
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'ST07 setup: c5 joins bill 5000');
SELECT id AS j1 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = 5000 AND NOT is_discharged \gset
SELECT id AS j5 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(5) AND id_reservation = 5000 AND NOT is_discharged \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1000)', :j1)) ->> 'id')::bigint AS r1 \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 500)', :j5)) ->> 'id')::bigint AS r5 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'ST07 setup: c1 confirms 1,000');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000},{"id_debt_request":%s,"amount":500}]')$$, :r1, :r5),
  'DEBT_NOT_CONFIRMED', 'ST07 c5 has not confirmed yet');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.answer_debt_request(901, %s, true, 5000)', :r5), 'ST07 setup: c5 confirms 500');
-- each person once (0255): refused with INVALID_VALUE before anything is saved. The first fails before 0255: the second debt
-- of the same request hit its unique index, a raw 23505 the screen showed as "Something went wrong"
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":500},{"id_debt_request":%s,"amount":500},{"id_business_customer":5000,"amount":500}]')$$, :r5, :r5),
  'INVALID_VALUE', 'ST07 the same confirmed request twice (fails before 0255)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":"0%s","amount":500},{"id_debt_request":%s,"amount":500},{"id_business_customer":5000,"amount":500}]')$$, :r5, :r5),
  'INVALID_VALUE', 'ST07 the same request twice, once written with a leading 0');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000},{"id_business_customer":5000,"amount":250},{"id_business_customer":5000,"amount":250}]')$$, :r1),
  'INVALID_VALUE', 'ST07 the same customer twice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000},{"id_debt_request":%s,"amount":400},{"id_business_customer":5000,"amount":100}]')$$, :r1, :r5),
  'DEBT_AMOUNT_CHANGED', 'ST07 c5 confirmed 500, not 400');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000},{"id_debt_request":%s,"amount":500}]')$$, :r1, :r5),
  'ST07 allowed: bill 5000 closes on c1 1,000 and c5 500, each from the request they confirmed');
SELECT id AS b1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT id AS b5 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(5) AND NOT is_deleted \gset
SELECT is((SELECT count(*)::int FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5000 AND type = 'debt'
             AND id_debt_request IN (:r1, :r5)), 2, 'ST07 each debt row names its request');

-- ST08 money back off whom staff chose; each refusal saves nothing
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":600}]')$$, :b5),
  'INVALID_VALUE', 'ST08 more off the tabs than goes back');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 1000, 'cash', 'cold', '[{"id_business_customer":%s,"amount":600}]')$$, :b5),
  'BILL_CHANGED', 'ST08 more than c5 owes on this bill');
SELECT atk.refused(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":5000,"amount":500}]')$$,
  'NOT_FOUND', 'ST08 Ahmed is not on this bill''s tab');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":250},{"id_business_customer":%s,"amount":250}]')$$, :b5, :b5),
  'INVALID_VALUE', 'ST08 the same person twice');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":"500"}]')$$, :b5),
  'INVALID_VALUE', 'ST08 an amount written as text');
SELECT atk.refused(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[]')$$,
  'REFUND_MORE_THAN_PAID', 'ST08 nobody''s tab: 500 cash for a bill that took no money');
SELECT atk.refused(atk.owner(901), format($$SELECT public.return_items(gen_random_uuid(), 5000, '[{"id_reservation_order":%s,"quantity":1}]', true, 'cash', 'back', '[]')$$,
    (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL AND NOT is_deleted LIMIT 1)),
  'REFUND_MORE_THAN_PAID', 'ST08 return_items passes the choice on too');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":500}]')$$, :b5),
  'NO_PERMISSION', 'ST08 a waiter without corrections');
SELECT gen_random_uuid() AS k \gset
SELECT atk.val(atk.owner(901), format($$SELECT public.refund_bill(%L, 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":500}]')$$, :'k', :b5)) AS first \gset
SELECT is((:'first'::jsonb -> 'money_back' ->> 'refund')::numeric, 0::numeric, 'ST08 allowed: 500 off c5''s tab only, no cash');
SELECT is((SELECT array_agg(debt ORDER BY id) FROM public.business_customer WHERE id_business = 901 AND id IN (:b1, :b5)), ARRAY[1000, 0]::numeric[],
  'ST08 c1 still owes 1,000, c5 nothing');
SELECT is(atk.val(atk.owner(901), format($$SELECT public.refund_bill(%L, 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":500}]')$$, :'k', :b5)),
  :'first'::jsonb, 'ST08 "Try again" with the same key answers the first result and saves nothing more');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5000 AND type = 'debt' AND amount < 0), 1,
  'ST08 one money-back row, not two');

-- ST09 a person listed without an amount gives as much as they still owe of what is left (the window of items back or of a
-- payment fixed cannot know the amount first); c1 still owes 1,000 on bill 5000, and c5's part all came back in ST08
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 500, 'cash', 'cold', '[{"id_business_customer":%s,"amount":0}]')$$, :b1),
  'INVALID_VALUE', 'ST09 an amount of 0');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 300, 'cash', 'cold', '[{"id_business_customer":%s}]')$$, :b5),
  'NOT_FOUND', 'ST09 c5 is no longer on the tab: all of their part came back');
SELECT is((atk.val(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 700, 'cash', 'cold', '[{"id_business_customer":%s}]')$$, :b1))
    -> 'money_back'), jsonb_build_object('debt', 700, 'debts', jsonb_build_array(jsonb_build_object('id_business_customer', :b1, 'amount', 700)),
    'write_off', 0, 'forgiven', 0, 'refund', 0, 'refund_money', NULL),
  'ST09 allowed: c1 listed alone, 700 comes off their tab (no money handed over: refund_money null, 0276)');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :b1), 300::numeric, 'ST09 c1 owes 300 now');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), 5000, 300, 'cash', 'cold', '[{"id_business_customer":%s,"amount":100}]')$$, :b1),
  'REFUND_MORE_THAN_PAID', 'ST09 100 off c1''s tab as typed, the 200 left cannot be money: none came in on this bill');
SELECT is(atk.drift(), '', 'ST01-ST09 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/63_debt_requests.sql — category N36 (0235–0237), N37 (0289): DEBT CONFIRMED FIRST RULE. A debt on a customer with the
-- app is asked before it exists: staff pick a guest at the table by nickname (never a phone or an email), the customer
-- confirms with a phone of their own or denies, and only a confirmed request becomes the bill's debt, for exactly its
-- amount. Staff see the name and phone only once confirmed; a request is taken back while the bill is open; closing the
-- bill, a removal or a deleted account erases a phone shared for a debt never made. Every refusal saves nothing
-- (atk.refused), the table refuses what the functions refuse (DATABASE IS THE GATE RULE), and another business never sees
-- or touches 901's requests. Seed: c1 at 901's bill 5000, c2 at 901's bill 5001, a 1,500 cola on each; c1 has the phone
-- 5001 ('07722222222'), c5 the phone 5000.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- c5 sits at bill 5000 too (a second guest at the table)
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'N36 setup: c5 joins bill 5000');
SELECT id AS j5 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(5) AND NOT is_discharged \gset

-- staff see who sits at the table by nickname, and nothing private
SELECT atk.val(atk.staff(901, 5003), 'SELECT public.list_bill_debts(5000)') AS people \gset
SELECT is((SELECT string_agg(p ->> 'nickname', ',' ORDER BY p ->> 'nickname') FROM jsonb_array_elements(:'people'::jsonb -> 'people') p),
  'nick_c1,nick_c5', 'N36 staff see the two guests at bill 5000 by nickname');
SELECT ok(:'people' NOT LIKE '%0772%' AND :'people' NOT LIKE '%0771%' AND :'people' NOT LIKE '%@%' AND :'people' NOT LIKE '%Customer c%',
  'N36 no phone, email or account name before anyone confirms');
SELECT is(atk.val(atk.staff(902, 5003), 'SELECT public.list_bill_debts(5000)') -> 'requests', '[]'::jsonb, 'N36 902''s bill 5000 is its own');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.list_bill_debts(999999)', 'NOT_FOUND', 'N36 a bill that does not exist');

-- asking: the amount and the seat are checked
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 0)', atk.ctx('join_c1')), 'INVALID_VALUE', 'N36 a debt of 0');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, NULL)', atk.ctx('join_c1')), 'INVALID_VALUE', 'N36 no amount');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, -5)', atk.ctx('join_c1')), 'NEGATIVE_VALUE', 'N36 a negative debt');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 9000000000000000000)', atk.ctx('join_c1')), 'NUMBER_TOO_BIG', 'N36 a debt past the number limit');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c1')), 'NOT_FOUND', 'N36 902 asks a guest of 901');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.ask_debt(999999, 1500)', 'NOT_FOUND', 'N36 a seat that does not exist');
SELECT is(atk.run(jsonb_build_object('role', current_user), format($$INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount)
  VALUES (901, %s, 5003, 0)$$, atk.ctx('join_c1'))), '23514', 'N36 table: an amount of 0, written past the function');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c1'))) ->> 'id')::bigint AS r1 \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j5)) ->> 'id')::bigint AS r0 \gset
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1000)', atk.ctx('join_c1')), 'DEBT_ALREADY_ASKED', 'N36 a second open request for one guest');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'debt_request' AND id_customer IN (atk.c(1), atk.c(5)))::int, 2,
  'N36 each asked guest gets the question on their phone');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'debt_request' AND record_id = :r1)::int, 1, 'N36 asking leaves a Log row');

-- the customer sees their own request only
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debt_requests()') -> 0) - 'asked_at',
  jsonb_build_object('id_business', 901, 'id', :r1, 'business', 'Attack 901', 'slug', (SELECT organization_slug FROM public.business WHERE id = 901),
    'amount', 1500, 'currency', 'IQD'),
  'N36 c1 sees which place asks how much');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_debt_requests()'), '[]'::jsonb, 'N36 c2 sees nobody else''s');

-- not confirmed: the bill does not close on it
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s)$$, :r1),
  'DEBT_NOT_CONFIRMED', 'N36 close on a debt c1 has not confirmed');

-- answering: only c1, with a phone of their own
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'NOT_FOUND', 'N36 c2 confirms c1''s debt');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(902, %s, true, 5001)', :r1), 'NOT_FOUND', 'N36 the wrong business');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, NULL)', :r1), 'INVALID_VALUE', 'N36 no answer');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, false, 5001)', :r1), 'INVALID_VALUE', 'N36 a phone with a denial');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true)', :r1), 'PHONE_REQUIRED', 'N36 confirm without a phone');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5000)', :r1), 'NOT_FOUND', 'N36 confirm with c5''s phone');
-- N37 (0289): an account with no name yet (made with Face ID, which asks nothing: PASSKEY SIGN-UP RULE) adds it first
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.update_my_profile(NULL, 'nick_c1', NULL, 'system')$$, 'N37 setup: c1 has no name');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'NAME_REQUIRED',
  'N37 an account with no name confirms nothing: staff call about a debt by name');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.update_my_profile('   ', 'nick_c1', NULL, 'system')$$, 'N37 setup: c1''s name is only spaces');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'NAME_REQUIRED', 'N37 spaces are no name');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.update_my_profile('Customer c1', 'nick_c1', NULL, 'system')$$, 'N37 setup: c1 adds their name on Account');
SELECT is(atk.val(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1)) ->> 'status', 'confirmed', 'N36 c1 confirms');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'N36 the same answer again ("Try again")');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, false)', :r1), 'DEBT_ALREADY_ANSWERED', 'N36 deny after confirming');

-- now staff see the name and phone of the one who confirmed, and still only the nickname of the other
SELECT atk.val(atk.staff(901, 5003), 'SELECT public.list_bill_debts(5000)') AS seen \gset
SELECT is((SELECT r ->> 'status' || '|' || (r ->> 'name') || '|' || (r ->> 'phone') FROM jsonb_array_elements(:'seen'::jsonb -> 'requests') r
            WHERE (r ->> 'id')::bigint = :r1), 'confirmed|Customer c1|07722222222', 'N36 confirmed: c1''s name and the phone they chose');
SELECT is((SELECT r - 'asked_at' - 'id' - 'id_join' FROM jsonb_array_elements(:'seen'::jsonb -> 'requests') r WHERE (r ->> 'id')::bigint = :r0),
  jsonb_build_object('nickname', 'nick_c5', 'amount', 1500, 'status', 'pending', 'name', NULL, 'phone', NULL, 'answered_at', NULL),
  'N36 waiting: c5 only by nickname');

-- closing: the request alone, for exactly its amount
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_business_customer => 5000, p_id_debt_request => %s)$$, :r1),
  'INVALID_VALUE', 'N36 a request and a business customer together');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_business_customer => 5000, p_name => 'Sara')$$,
  'INVALID_VALUE', 'N36 a name without a request');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash', p_id_debt_request => %s)$$, :r1),
  'INVALID_VALUE', 'N36 a request without a debt');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debt_amount => 1000, p_write_off_amount => 500,
  p_note => 'x', p_id_debt_request => %s)$$, :r1), 'DEBT_AMOUNT_CHANGED', 'N36 a debt of 1,000 on a request c1 confirmed for 1,500');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s)$$, :r1),
  'NOT_FOUND', 'N36 902 closes its own bill 5000 on 901''s request');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_debt_request => %s)$$, :r1),
  'NOT_FOUND', 'N36 a request of bill 5000 on bill 5001');
-- c1's account name is already another customer's (capitals ignored): the full name is typed (CUSTOMER NAME RULE)
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('customer C1', '07799990001')$$,
  'N36 setup: a customer without the app called "customer C1"');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s)$$, :r1),
  'CUSTOMER_NAME_TAKEN', 'N36 c1''s name is another customer''s: staff are asked for the full name');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s, p_name => ' CUSTOMER c1 ')$$, :r1),
  'CUSTOMER_NAME_TAKEN', 'N36 the same name typed again, in other capitals');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill('63636363-0000-4000-8000-000000000001', 5000, 'debt', p_id_debt_request => %s, p_name => 'Customer c1 Hassan')$$, :r1),
  'N36 bill 5000 closes on c1''s confirmed debt, under the full name typed');
SELECT is((SELECT name || '|' || phone_number || '|' || trim_scale(debt) FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1)),
  'Customer c1 Hassan|07722222222|1500', 'N36 c1 is the business''s customer, with the phone they chose and the debt');
SELECT is((SELECT id_debt_request FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5000 AND type = 'debt'), :r1::bigint,
  'N36 the debt names the request');
SELECT is((SELECT status FROM public.debt_confirmation WHERE id_business = 901 AND id_customer = atk.c(1)), 'confirmed', 'N36 recorded as confirmed, nobody asked twice');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'debt_question')::int, 0, 'N36 no "confirm this debt" push after the fact');
SELECT is((SELECT string_agg(status || '/' || (phone_number IS NULL), ',' ORDER BY id) FROM public.debt_request WHERE id_business = 901 AND id IN (:r0, :r1)),
  'used/false,closed/true', 'N36 the bill closed: c1''s request is used, c5''s waiting one is closed');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill('63636363-0000-4000-8000-000000000001', 5000, 'debt', p_id_debt_request => %s, p_name => 'Customer c1 Hassan')$$, :r1),
  'N36 "Try again" gets the saved answer');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_debt_request = :r1)::int, 1, 'N36 one debt for one request');
SELECT is(atk.val(atk.cust(atk.c(5)), 'SELECT public.list_my_debt_requests()'), '[]'::jsonb, 'N36 c5 is not asked any more');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.answer_debt_request(901, %s, true, 5000)', :r0), 'DEBT_REQUEST_ENDED', 'N36 c5 answers after the bill closed');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r1), 'DEBT_ALREADY_USED', 'N36 remove a debt already on the closed bill');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r0), 'BILL_CLOSED', 'N36 remove on a closed bill');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j5), 'BILL_CLOSED', 'N36 ask on a closed bill');

-- an inactive customer takes no new debt: refused when asked, before their phone is (0287). Example: the owner turned
-- Omar's Active off; he sat down with the app, said yes to 30,000, and only Close refused it.
SELECT id AS bc1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.join_reservation(901, 5001, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5001)), 'N36 setup: c1 sits at bill 5001');
SELECT id AS j1b FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_discharged \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_business_customer(%s, 'Customer c1 Hassan', '07722222222', NULL, false, false)$$, :bc1),
  'N36 setup: the owner turns c1''s Active off');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j1b), 'CUSTOMER_INACTIVE',
  'N36 an inactive customer is not asked, and their phone gets nothing');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_business_customer(%s, 'Customer c1 Hassan', '07722222222', NULL, true, false)$$, :bc1),
  'N36 setup: Active on again');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j1b)) ->> 'id')::bigint AS r6 \gset
SELECT is((SELECT status FROM public.debt_request WHERE id_business = 901 AND id = :r6), 'pending', 'N36 active again: the question goes');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r6), 'N36 setup: the question taken back');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.leave_table(901)', 'N36 setup: c1 leaves bill 5001');

-- bill 5001: taken back after a confirmation, denied, and the customer deleting the account
SELECT (atk.val(atk.cust(atk.c(2)), $$SELECT public.add_contact('07733333333')$$) ->> 'id')::bigint AS ph2 \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c2'))) ->> 'id')::bigint AS r2 \gset
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_debt_request(901, %s, true, %s)', :r2, :ph2), 'N36 setup: c2 confirms');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.remove_debt_request(%s)', :r2), 'NOT_FOUND', 'N36 902 removes 901''s request');
SELECT is(atk.val(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r2)) ->> 'status', 'removed', 'N36 staff take it back: the wrong guest');
SELECT is((SELECT status || '/' || (name IS NULL) || '/' || (phone_number IS NULL) FROM public.debt_request WHERE id_business = 901 AND id = :r2),
  'removed/true/true', 'N36 the name and phone c2 shared are erased');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r2), 'N36 removing again answers the same');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_debt_request => %s)$$, :r2), 'NOT_FOUND',
  'N36 close on a removed request');
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.answer_debt_request(901, %s, true, %s)', :r2, :ph2), 'DEBT_REQUEST_ENDED', 'N36 c2 answers a removed request');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c2'))) ->> 'id')::bigint AS r3 \gset
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_debt_request(901, %s, false)', :r3), 'N36 setup: c2 denies');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_debt_request => %s)$$, :r3), 'DEBT_DENIED',
  'N36 close on a denied debt');
SELECT is((SELECT r ->> 'status' FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), 'SELECT public.list_bill_debts(5001)') -> 'requests') r
            WHERE (r ->> 'id')::bigint = :r3), 'denied', 'N36 staff see the denial');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r3), 'N36 staff clear the denial they read');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c2'))) ->> 'id')::bigint AS r4 \gset
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_debt_request(901, %s, true, %s)', :r4, :ph2), 'N36 setup: c2 confirms again');
SELECT atk.allowed(atk.cust(atk.c(2)), 'SELECT public.delete_customer_account()', 'N36 setup: c2 deletes the account');
SELECT is((SELECT status || '/' || (name IS NULL) || '/' || (phone_number IS NULL) FROM public.debt_request WHERE id_business = 901 AND id = :r4),
  'closed/true/true', 'N36 a deleted account: the request ends and what c2 shared is erased');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_debt_request => %s)$$, :r4), 'NOT_FOUND',
  'N36 close on the request of a deleted account');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', atk.ctx('join_c2')), 'CUSTOMER_LEFT', 'N36 ask a guest who left');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.remove_debt_request(%s)', :r4), 'DEBT_REQUEST_ENDED', 'N36 remove the request of a deleted account');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.delete_customer_account()', 'N36 setup: c1 deletes the account');
SELECT is((SELECT status || '/' || (name IS NULL) || '/' || (phone_number IS NULL) FROM public.debt_request WHERE id_business = 901 AND id = :r1),
  'used/true/true', 'N36 c1''s used request keeps its status; what they shared is erased (the business keeps its own customer row)');

-- a customer with the app, picked from the customer list by hand: refused, they confirm first
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_business_customer => %s)$$,
  (SELECT id FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1))), 'DEBT_NEEDS_CONFIRMATION', 'N36 a customer with the app chosen by hand');

-- the table refuses past every function (DATABASE IS THE GATE RULE)
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE sql AS $f$ SELECT atk.run(jsonb_build_object('role', current_user), p_sql) $f$;
SELECT is(pg_temp.direct(format($$INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount, status, confirmed_at, name, phone_number)
  VALUES (901, %s, 5003, 1500, 'confirmed', now(), 'x', '1')$$, :j5)), 'INVALID_VALUE', 'N36 table: a request born confirmed');
SELECT is(pg_temp.direct(format($$INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount) VALUES (901, %s, 5003, 1500)$$, :j5)),
  'CUSTOMER_LEFT', 'N36 table: a request on a closed bill (closing it sent every guest away)');
SELECT is(pg_temp.direct(format($$UPDATE public.debt_request SET status = 'confirmed', confirmed_at = now(), ended_at = NULL WHERE id_business = 901 AND id = %s$$, :r3)),
  'INVALID_VALUE', 'N36 table: a denial turned into a confirmation');
SELECT is(pg_temp.direct(format($$UPDATE public.debt_request SET amount = 9 WHERE id_business = 901 AND id = %s$$, :r1)), 'INVALID_VALUE', 'N36 table: the amount changed');
SELECT is(pg_temp.direct(format($$UPDATE public.debt_request SET phone_number = '07799999999' WHERE id_business = 901 AND id = %s$$, :r1)),
  'INVALID_VALUE', 'N36 table: a phone set without a confirmation');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
  amount_in_base_currency, id_business_customer, id_staff, id_debt_request) VALUES (901, 5001, 5000, 1, 'debt', 1500, 0, 5000, 5003, %s)$$, :r1)),
  'INVALID_VALUE', 'N36 table: a confirmed request on a customer without the app');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
  amount_in_base_currency, id_staff, id_debt_request) VALUES (901, 5001, 5000, 1, 'payment', 'cash', 1500, 0, 5003, %s)$$, :r1)),
  '23514', 'N36 table: a request named on a payment');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
  amount_in_base_currency, id_business_customer, id_staff) VALUES (901, 5001, 5000, 1, 'debt', 1500, 0, %s, 5003)$$,
  (SELECT id FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1)))), 'DEBT_NEEDS_CONFIRMATION', 'N36 table: an app customer''s debt with no request');
SELECT ok(NOT has_table_privilege('authenticated', 'public.debt_request', 'INSERT') AND NOT has_table_privilege('authenticated', 'public.debt_request', 'UPDATE'),
  'N36 no login writes the requests');
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT count(*) FROM public.debt_request'), '42501', 'N36 staff cannot read the requests past the functions');

-- a hybrid shop PC asks for its tablets; the cloud's own logins of a hybrid business may not
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_bill_debts_server(5001)', 'SYNC_NOT_HYBRID',
  'N36 a cloud business''s shop PC does not ask for tablets that have their own cloud login');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5001, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5001)), 'N36 setup: c5 joins bill 5001');
SELECT id AS j5b FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(5) AND NOT is_discharged \gset
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SET LOCAL app.origin = '';
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j5b), 'HYBRID_READ_ONLY', 'N36 the cloud address of a hybrid business asks nothing');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.ask_debt_server(999999, %s, 1500)', :j5b),
  'NOT_FOUND', 'N36 the shop PC names a staff member the cloud does not have');
SELECT (atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.ask_debt_server(5003, %s, 1500)', :j5b)) ->> 'id')::bigint AS r5 \gset
SELECT is((SELECT id_staff FROM public.debt_request WHERE id_business = 901 AND id = :r5), 5003::bigint, 'N36 the request names who asked on the shop PC');
SELECT is(pg_temp.direct(format($$UPDATE public.debt_request SET status = 'confirmed', confirmed_at = now(), name = 'Someone else', phone_number = '07711111111'
  WHERE id_business = 901 AND id = %s$$, :r5)), 'NAME_REQUIRED', 'N37 table: a confirmation under a name that is not the customer''s');
SELECT is((atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.read_bill_debts(5001)') -> -1) - 'id',
  jsonb_build_object('status', 'pending', 'id_customer', atk.c(5), 'name', NULL, 'phone', NULL, 'amount', 1500), 'N36 the shop PC reads the waiting request, no phone');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.answer_debt_request(901, %s, true, 5000)', :r5), 'N36 setup: c5 confirms');
SELECT is(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.read_bill_debts(5001)') -> -1 ->> 'phone', '07711111111',
  'N36 confirmed: the shop PC gets the phone c5 chose, to close the bill with it');
SELECT is(atk.run(atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.read_bill_debts(5001)'), 'SERVER_REPLACED',
  'N36 901''s shop PC under 902''s name reads nothing');
SELECT is(jsonb_array_length(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_bill_debts_server(5001)') -> 'people'), 1,
  'N36 the shop PC lists the guests for its tablets');
SELECT is(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.remove_debt_request_server(%s)', :r5)) ->> 'status', 'removed',
  'N36 the shop PC takes a request back for its tablet');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.remove_debt_request_server(%s)', :r1), 'DEBT_ALREADY_USED',
  'N36 ...but never one already on a closed bill');

SELECT * FROM finish();
ROLLBACK;

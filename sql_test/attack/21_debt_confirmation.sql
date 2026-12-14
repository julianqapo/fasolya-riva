-- sql_test/attack/21_debt_confirmation.sql — DEBT CONFIRMATION RULE (0066, categories B, E, N, Q): a debt put on a
-- customer's app account asks them to confirm or deny it. Who can answer, read or write the questions; a no-app customer
-- is not asked; a debt pushed from the shop's PC (or written there by hand) is asked about too; a retry asks once; the
-- answer is final and never changes the business's books.
-- Seed: customer c1 joined 901's bill 5000, c2 joined 901's bill 5001; each bill holds a 1,500 line.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- D01: Riva's cashier closes bill 5000 on c1's account (c1 joined it by its QR code): c1 is asked
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c1'))) ->> 'id') AS bc1 \gset
-- since 0235 a debt on an app customer needs their confirmed request first (63_debt_requests); the question this file
-- tests comes from a debt made before 0235, or pushed by a shop PC still on an older version, so it is written that way
ALTER TABLE public.reservation_transaction DISABLE TRIGGER trg_reservation_transaction_debt_join;
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
  id_business_customer, id_staff) VALUES (901, 5000, 5000, 1, 'debt', 1500, 1500, :bc1, 5003);
ALTER TABLE public.reservation_transaction ENABLE TRIGGER trg_reservation_transaction_debt_join;
SELECT (SELECT id FROM public.debt_confirmation WHERE id_business = 901 AND id_customer = atk.c(1)) AS q1 \gset
SELECT is((SELECT status || '/' || (answered_at IS NULL) FROM public.debt_confirmation WHERE id_business = 901 AND id = :q1), 'pending/true',
  'D01 c1 is asked to confirm the debt');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0) - 'created_at' - 'answered_at' - 'id',
  jsonb_build_object('id_business', 901, 'business_name', 'Attack 901', 'id_reservation', 5000, 'amount', 1500, 'still_owed', 1500,
                     'currency', jsonb_build_object('code', 'IQD', 'symbol', (SELECT symbol FROM public.currency WHERE id_business = 901 AND is_base)), 'status', 'pending',
                     'pay_methods', '[]'::jsonb),
  'D01 c1''s "My debts" shows it: who, which bill, how much in which currency (code and symbol: 0191; no decimal places, 0244), not answered');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_debts()'), '[]'::jsonb, 'D01 c2 sees no debt of c1''s');

-- D02: a customer without the app (Ahmed, by name and phone) is not asked
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_business_customer => 5000)$$,
  'D02 setup: bill 5001 goes on Ahmed''s tab');
SELECT is((SELECT count(*) FROM public.debt_confirmation WHERE id_business = 901)::int, 1, 'D02 a no-app customer''s debt asks nobody');

-- D03: who may answer (B: another customer's question answers like a missing one)
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'NOT_FOUND', 'D03 c2 denies c1''s debt');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(902, %s, false)', :q1), 'NOT_FOUND', 'D03 c1 names the wrong business');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.answer_debt(901, %s, true)', :q1), 'NO_PERMISSION', 'D03 the cashier confirms for c1');
SELECT atk.refused(atk.owner(901), format('SELECT public.answer_debt(901, %s, true)', :q1), 'NO_PERMISSION', 'D03 the owner confirms for c1');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.answer_debt(901, %s, true)', :q1),
  'NO_PERMISSION', 'D03 the shop''s PC confirms for c1');
SELECT is(atk.run(atk.anon(), format('SELECT public.answer_debt(901, %s, true)', :q1)), '42501', 'D03 anon');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, NULL)', :q1), 'INVALID_VALUE', 'D03 no answer');

-- D04: nobody writes the questions directly (E)
SELECT is(atk.run(c, s), '42501', 'D04 ' || n || ': ' || left(s, 40))
  FROM (VALUES (atk.cust(atk.c(1)), 'c1'), (atk.owner(901), 'the owner'), (atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'the sync account')) v(c, n),
       unnest(ARRAY[format($$UPDATE public.debt_confirmation SET status = 'confirmed' WHERE id = %s$$, :q1),
                    format($$DELETE FROM public.debt_confirmation WHERE id = %s$$, :q1),
                    format($$INSERT INTO public.debt_confirmation (id_business, id_reservation_transaction, id_customer) VALUES (901, 1, %L)$$, atk.c(2))]) s;

-- D05: who reads the questions (N)
SELECT is(atk.q(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.debt_confirmation'), '1', 'D05 c1 reads their own question');
SELECT is(atk.q(atk.cust(atk.c(2)), 'SELECT count(*) FROM public.debt_confirmation'), '0', 'D05 c2 reads none');
SELECT is(atk.q(atk.staff(901, 5003), 'SELECT count(*) FROM public.debt_confirmation'), '1', 'D05 allowed: staff who handle debts');
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.debt_confirmation'), '0', 'D05 staff with no debt permission read none');
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.debt_confirmation'), '0', 'D05 another business''s staff read none (A)');
SELECT is(atk.q(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT count(*) FROM public.debt_confirmation'), '1',
  'D05 allowed: the business''s own local server');
SELECT is((SELECT string_agg(tablename || '.' || policyname, ', ') FROM pg_policies WHERE schemaname = 'public'
            AND tablename IN ('reservation_transaction', 'business_customer') AND qual ~ 'auth\.uid\(\)'), NULL,
  'D05 GUARD customers have no read of the business''s debt rows: only list_my_debts shows them');

-- D06: the answer is final, a retry is harmless, and the business's books never change
SELECT atk.fp() AS books_before \gset
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1))) ->> 'status', 'denied', 'D06 c1 denies the debt');
SELECT is((SELECT status || '/' || (answered_at IS NOT NULL) FROM public.debt_confirmation WHERE id_business = 901 AND id = :q1), 'denied/true',
  'D06 the denial is saved with its time');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = :bc1), 1500::numeric,
  'D06 the business''s books still hold the debt (marked disputed on the owner''s screen, corrected only by the owner)');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'D06 allowed: the same answer again ("Try again")');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, true)', :q1), 'DEBT_ALREADY_ANSWERED', 'D06 confirm after denying');

-- D07: what is still owed follows payments
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), %s, 5000, 1000, 5000, 'cash')$$, :bc1),
  'D07 setup: c1 pays 1,000');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 ->> 'still_owed', '500.000', 'D07 "My debts" shows 500 still owed');

-- D08 (Q): the shop's PC pushes a debt (made there, or written there by hand) on c2's account: c2 is asked too
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c2'))) ->> 'id') AS bc2 \gset
INSERT INTO public.business_customer (id, id_business, name, id_customer) VALUES (5100, 901, 'Ghost', 'ffffffff-0000-4000-8000-00000000dead');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SET LOCAL app.origin = '';
CREATE FUNCTION pg_temp.push(p_queue bigint, p_id bigint, p_bc bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', p_queue, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload', jsonb_build_object(
      'id', p_id, 'id_business', 901, 'id_reservation', 5001, 'id_currency', 5000, 'exchange_rate', 1, 'type', 'debt', 'is_change', false,
      'amount', 50000, 'amount_in_base_currency', 50000, 'id_business_customer', p_bc, 'created_at', '2026-11-23T02:00:00+00:00')))::text)) $f$;
SELECT is(pg_temp.push(1, 7100, :bc2), 'ok', 'D08 the push of a 50,000 debt on c2 is saved (sync never stops)');
SELECT is((SELECT status FROM public.debt_confirmation WHERE id_business = 901 AND id_reservation_transaction = 7100 AND id_customer = atk.c(2)), 'pending',
  'D08 c2 is asked about the pushed debt');
SELECT is(pg_temp.push(1, 7100, :bc2), 'ok', 'D08 the same push again (a retry)');
SELECT is((SELECT count(*) FROM public.debt_confirmation WHERE id_business = 901 AND id_reservation_transaction = 7100)::int, 1, 'D08 a retry asks once');
SELECT is(pg_temp.push(2, 7101, 5100), 'ok', 'D08 a pushed debt on a link to an account that does not exist is saved');
SELECT is((SELECT count(*) FROM public.debt_confirmation WHERE id_business = 901 AND id_reservation_transaction = 7101)::int, 0, 'D08 ...and asks nobody');
SELECT is((atk.val(atk.cust(atk.c(2)), format('SELECT public.answer_debt(901, %s, false)',
            (SELECT id FROM public.debt_confirmation WHERE id_business = 901 AND id_reservation_transaction = 7100)))) ->> 'status', 'denied',
  'D08 c2 denies the forged debt');
SELECT is(atk.push_totals(901, 3), 'ok', 'D08 the shop PC then pushes its own new totals for the two debts (bill, customers)');

-- D09: a deleted account answers nothing
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.delete_customer_account()', 'D09 setup: c1 deletes the account');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'CUSTOMER_INACTIVE', 'D09 a deleted account');
-- D11 (0082, ONE LOGIN TWO APPS RULE point 4): the login opens a new account; the old account's debts are not its own.
-- Test setup: one transaction is one now(), so the old account's questions are moved a day back
ALTER TABLE public.debt_confirmation DISABLE TRIGGER USER;
UPDATE public.debt_confirmation SET created_at = now() - interval '1 day' WHERE id_customer = atk.c(1);
ALTER TABLE public.debt_confirmation ENABLE TRIGGER USER;
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.register_customer('New account', 'newacc')$$, 'D11 allowed: c1 opens a new account');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'NOT_FOUND', 'D11 the new account answers the old account''s debt');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()')::text || '/' || atk.val(atk.cust(atk.c(1)), 'SELECT to_jsonb(count(*)) FROM public.debt_confirmation')::text,
  '[]/0', 'D11 "my debts" starts empty, and the old questions are not read');

-- D10 GUARD: the question is made for every positive debt row, sync pushes included (the trigger has no sync-push skip)
SELECT ok((SELECT pg_get_triggerdef(oid) !~ 'sync_push' FROM pg_trigger WHERE tgname = 'trg_reservation_transaction_debt_confirmation'),
  'D10 GUARD the question trigger also runs for sync pushes');

SELECT * FROM finish();
ROLLBACK;

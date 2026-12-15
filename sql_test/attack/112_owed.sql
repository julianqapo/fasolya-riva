-- sql_test/attack/112_owed.sql — read_owed (0354), the Dashboard's two money cards: the same totals as the Suppliers and Customers
-- tables, what is late by the business's own day, the unpaid bills; each part only for those who may see it, and 901's only.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
CREATE FUNCTION pg_temp.owed(b bigint, part text, k text) RETURNS numeric LANGUAGE sql AS $f$
  SELECT (atk.val(atk.owner(b), 'SELECT public.read_owed()') -> part ->> k)::numeric $f$;
CREATE FUNCTION pg_temp.same(b bigint) RETURNS boolean LANGUAGE sql AS $f$
  SELECT pg_temp.owed(b, 'suppliers', 'due') = (atk.val(atk.owner(b), $$SELECT public.list_suppliers('', 'name', false, 0)$$) ->> 'due')::numeric
     AND pg_temp.owed(b, 'customers', 'owed') = (atk.val(atk.owner(b), $$SELECT public.list_customers('all', '', 'name', false, 0)$$) ->> 'owed')::numeric $f$;
SELECT public.fn_business_today(901) AS today \gset
SELECT pg_temp.owed(901, 'suppliers', 'due') AS due0, pg_temp.owed(901, 'suppliers', 'overdue_due') AS late0, pg_temp.owed(901, 'suppliers', 'overdue') AS n0,
       pg_temp.owed(901, 'customers', 'owed') AS owed0, pg_temp.owed(901, 'customers', 'bills') AS bills0, pg_temp.owed(902, 'suppliers', 'due') AS other0 \gset
-- OW01 an invoice of 8,000 with no due day: owed, never late; due today: not late yet; due yesterday: late
SELECT (atk.val(atk.owner(901), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)') ->> 'id_invoice')::bigint AS inv \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 8000, 'purchase', %s)$$, :inv), 'OW01 setup: 8,000 of cola');
SELECT is(pg_temp.owed(901, 'suppliers', 'due') - :due0, 8000.000, 'OW01 owed: 8,000 more');
SELECT is(pg_temp.owed(901, 'suppliers', 'overdue') - :n0, 0::numeric, 'OW01 no due day: never late');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_invoice_due_date(%s, %L)', :inv, :'today'), 'OW02 setup: due today');
SELECT is(pg_temp.owed(901, 'suppliers', 'overdue') - :n0, 0::numeric, 'OW02 due today: not late yet');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_invoice_due_date(%s, %L)', :inv, :'today'::date - 1), 'OW02 setup: due yesterday');
SELECT is((pg_temp.owed(901, 'suppliers', 'overdue') - :n0)::text || '/' || (pg_temp.owed(901, 'suppliers', 'overdue_due') - :late0)::text, '1/8000.000', 'OW02 late: one invoice, 8,000');
-- OW03 a customer's bill put on their tab: one unpaid bill more, until nothing of it is owed
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5001, ''debt'', p_id_business_customer => 5000)', 'OW03 setup: bill 5001 on the tab');
SELECT pg_temp.owed(901, 'customers', 'owed') - :owed0 AS tab \gset
SELECT cmp_ok(:tab::numeric, '>', 0::numeric, 'OW03 owed more');
SELECT is(pg_temp.owed(901, 'customers', 'bills') - :bills0, 1::numeric, 'OW03 one unpaid bill more');
SELECT is(pg_temp.same(901), true, 'OW03 the same totals as the Suppliers and the Customers tables');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, %s, 5000, 'cash')$$, :tab), 'OW03 setup: all paid');
SELECT is(trim_scale(pg_temp.owed(901, 'customers', 'owed') - :owed0) || '/' || (pg_temp.owed(901, 'customers', 'bills') - :bills0), '0/0', 'OW03 paid: not counted any more');
-- OW04 who sees what
SELECT is(atk.val(atk.staff(901, 5001), 'SELECT public.read_owed()') -> 'suppliers', 'null'::jsonb, 'OW04 a waiter never sees what is owed to suppliers');
SELECT isnt(atk.val(atk.staff(901, 5001), 'SELECT public.read_owed()') -> 'customers', 'null'::jsonb, 'OW04 allowed: take_payment sees what customers owe');
SELECT is(atk.val(atk.staff(901, 5002), 'SELECT public.read_owed()'), '{"suppliers": null, "customers": null}'::jsonb, 'OW04 a login with no permission sees neither');
SELECT atk.refused(atk.staff(901, 5004), 'SELECT public.read_owed()', 'STAFF_INACTIVE', 'OW04 a suspended login');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.read_owed()', 'NO_PERMISSION', 'OW04 a customer');
SELECT atk.refused(atk.anon(), 'SELECT public.read_owed()', '42501', 'OW04 not signed in');
SELECT is(pg_temp.owed(902, 'suppliers', 'due'), :other0::numeric, 'OW04 another business''s total never moved');
SELECT * FROM finish();
ROLLBACK;

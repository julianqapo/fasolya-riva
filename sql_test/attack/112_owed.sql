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
-- OW05 (0358) a supplier who owes the business counts 0, never taken off what is owed to the others; within one supplier the
-- money still nets. Fails before 0358: Baghdad Drinks paid 3,000 in advance on an invoice with no goods took 3,000 off the
-- total (Fresh Farms owing 100,000 and Baghdad Drinks owing back 30,000 showed 70,000, less than the 100,000 overdue beside it)
SELECT pg_temp.owed(901, 'suppliers', 'due') AS due5, pg_temp.owed(901, 'suppliers', 'overdue_due') AS late5 \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.create_supplier(gen_random_uuid(), 'Baghdad Drinks', NULL)$$) ->> 'id')::bigint AS drinks \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :drinks)) ->> 'id_invoice')::bigint AS adv \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 3000, 5000, 'card')$$, :adv),
  'OW05 setup: 3,000 paid to Baghdad Drinks before any goods: they owe it back');
SELECT is(pg_temp.owed(901, 'suppliers', 'due'), :due5::numeric, 'OW05 a supplier who owes the business takes nothing off what is owed to the others');
SELECT is(pg_temp.same(901), true, 'OW05 the same total as under the Suppliers table');
SELECT is(pg_temp.owed(901, 'suppliers', 'overdue_due'), :late5::numeric, 'OW05 overdue unchanged');
SELECT (atk.val(atk.owner(901), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :drinks)) ->> 'id_invoice')::bigint AS crates \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 8000, 'purchase', %s)$$, :crates),
  'OW05 setup: 8,000 of cola from Baghdad Drinks, not paid');
SELECT is(pg_temp.owed(901, 'suppliers', 'due') - :due5, 5000.000, 'OW05 one supplier nets: 8,000 owed less the 3,000 they owe back');
SELECT is(pg_temp.same(901), true, 'OW05 still the same total as under the Suppliers table');
SELECT * FROM finish();
ROLLBACK;

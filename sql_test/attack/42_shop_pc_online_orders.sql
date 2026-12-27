-- sql_test/attack/42_shop_pc_online_orders.sql — hybrid online orders through the shop PC (0157, 0158).
-- The cloud: the business's active local server reads the nicknames of the customers who joined or ordered at its own
-- business, exactly the rows staff read, never a name or an email, never another business's customer, and nothing once
-- it was replaced (customer_server_read, 0157). The attack suite runs on the cloud, so list_app_order_lines (0158, local
-- only) is checked here only to be absent; who may call it and what it returns is checked by sql_test/70_sync.sql (local)
-- and shop-pc/server/src/cloud/orders.int.test.ts.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead') AS old_pc \gset

-- O01 the shop PC reads the nickname of a customer seated at its business (c1 joined bill 5000)
SELECT is(atk.q(:'pc', format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(1))), '1', 'O01 the shop PC reads a seated customer');
-- O02 and of a customer who ordered from the app (c5 orders a takeaway, seated nowhere)
SELECT is(atk.q(:'pc', format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(5))), '0', 'O02 setup: c5 has not ordered yet');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'O02 setup: c5 orders a takeaway');
SELECT is(atk.q(:'pc', format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(5))), '1', 'O02 the shop PC reads a customer who ordered');
-- O03 never another business's customer (c3 sits at 902)
SELECT is(atk.q(:'pc', format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(3))), '0', 'O03 not a customer of another business');
-- O04 never the name or the email (CUSTOMER NAME READ RULE)
SELECT is(atk.q(:'pc', 'SELECT count(name) FROM public.customer'), '42501', 'O04 no name');
SELECT is(atk.q(:'pc', 'SELECT count(email) FROM public.customer'), '42501', 'O04 no email');
-- O05 a replaced server reads nobody (ONE ACTIVE SERVER RULE)
SELECT is(atk.q(:'old_pc', 'SELECT count(*) FROM public.customer'), '0', 'O05 a replaced shop PC reads no customer');
-- O06 a deleted account is read by nobody
UPDATE public.customer SET is_deleted = true, deleted_at = now(), email = NULL, name = NULL, nickname = NULL WHERE id = atk.c(1);
SELECT is(atk.q(:'pc', format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(1))), '0', 'O06 not a deleted customer');
-- O07 the shop PC still writes no customer row (RPC ONLY RULE)
SELECT is(atk.run(:'pc', format('UPDATE public.customer SET nickname = %L WHERE id = %L', 'x', atk.c(5))), '42501', 'O07 no direct write');
-- O08 the function of 0158 is not on the cloud: it takes the business as an input (the dead cancel helpers were dropped in 0441)
SELECT is(to_regprocedure('public.list_app_order_lines(bigint,bigint[])'), NULL, 'O08 list_app_order_lines exists only on the shop PC');
SELECT is(to_regprocedure('public.remove_app_line_after_cancel(bigint,bigint)'), NULL, 'O08 remove_app_line_after_cancel is absent');
SELECT is(to_regprocedure('public.list_removed_app_order_lines(bigint)'), NULL, 'O08 list_removed_app_order_lines is absent');

SELECT * FROM finish();
ROLLBACK;

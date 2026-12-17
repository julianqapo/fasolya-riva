-- sql_test/attack/113_menu_makes_prepared.sql — MENU MAKES PREPARED RULE (0357): create_product always adds a product made by
-- the business, and takes no input that could say otherwise; a bought product comes in only on a supplier's paper.
-- Categories C (permission), V (values), E (what it saves).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- MP01 a product added from the Menu is made here, whoever adds it
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Soup","ar":"-","syr":"-","ku":"-"}', 'piece')$$) ->> 'id')::bigint AS soup \gset
SELECT is((SELECT is_prepared FROM public.product WHERE id_business = 901 AND id = :soup), true, 'MP01 the Menu adds a dish made here');
SELECT is((SELECT (details ->> 'is_prepared')::boolean FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = :soup
             AND action = 'insert' ORDER BY id DESC LIMIT 1), true, 'MP01 its Log row says so');
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Salad","ar":"-","syr":"-","ku":"-"}', 'piece')$$) ->> 'id')::bigint AS salad \gset
SELECT is((SELECT is_prepared FROM public.product WHERE id_business = 901 AND id = :salad), true, 'MP01 a staff member with the menu permission too');

-- MP02 the old input is gone: a call that still sends it finds no such function and saves nothing
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false)$$,
  '42883', 'MP02 a bought product asked of the Menu (the removed p_is_prepared) is refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(p_request_key => gen_random_uuid(), p_id_menu => 5000,
  p_name => '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', p_unit => 'piece', p_is_prepared => false)$$, '42883', 'MP02 by name too');

-- MP03 the rest still refused as before
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece')$$,
  'NO_PERMISSION', 'MP03 the waiter adds a product');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'portion')$$,
  'INVALID_VALUE', 'MP03 a unit that is gone (no unit at all means piece: UNIT RULE, 112 UW04)');
SELECT atk.refused(atk.owner(902), $$SELECT public.create_product(gen_random_uuid(), 999999, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece')$$,
  'NOT_FOUND', 'MP03 a section that is not this business''s');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece')$$,
  'NO_PERMISSION', 'MP03 a customer');

-- MP04 a bought product comes in on a supplier's paper, with its stock, and is not made here
SELECT atk.bought(atk.owner(901), 5000, '{"en":"Rice","ar":"-","syr":"-","ku":"-"}', 'kg') AS rice \gset
SELECT is((SELECT is_prepared FROM public.product WHERE id_business = 901 AND id = :rice), false, 'MP04 a product added on a paper is bought');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/32_product_description.sql — category D22 (0146): a dish's description (the line under it in the customer
-- app's menu). The owner and staff with manage_menu write it, per language, at most 120 characters each; nobody else,
-- never another business's product, never a removed one; the table itself refuses a bad one written past the function.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_description(5001, '{"en":"  Lamb, chicken and kofta ","ar":"","ku":"   "}')$$,
  'D22 allowed: manage_menu writes a description; blank languages are dropped and the text trimmed');
SELECT is((SELECT description FROM public.product WHERE id_business = 901 AND id = 5001), '{"en":"Lamb, chicken and kofta"}'::jsonb,
  'D22 saved as written, without the blank languages');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = 5001 AND action = 'update'
             AND details ? 'description'), 1::bigint, 'D22 the change is in the change history');
SELECT is((SELECT (r ->> 'description')::jsonb FROM jsonb_array_elements(atk.val(atk.staff(901, 5003),
             $$SELECT public.list_menu_products(NULL, NULL, 'name', false, 'en', 0)$$) -> 'rows') r WHERE (r ->> 'id')::bigint = 5001),
  '{"en":"Lamb, chicken and kofta"}'::jsonb, 'D22 the Menu page reads it back');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_description(5001, '{"en":"  "}')$$, 'D22 allowed: all blank clears it');
SELECT is((SELECT description FROM public.product WHERE id_business = 901 AND id = 5001), NULL, 'D22 cleared');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_product_description(5001, NULL)$$, 'D22 allowed: the owner; NULL clears it');

SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.set_product_description(5001, '{"en":"x"}')$$, 'NO_PERMISSION', 'D22 the waiter (no manage_menu)');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.set_product_description(5001, '{"en":"x"}')$$, 'NO_PERMISSION', 'D22 a customer');
SELECT atk.refused(atk.anon(), $$SELECT public.set_product_description(5001, '{"en":"x"}')$$, '42501', 'D22 not signed in (not granted to anon)');
SELECT atk.refused(atk.staff(902, 5003), $$SELECT public.set_product_description(999999, '{"en":"x"}')$$, 'NOT_FOUND', 'D22 a product that does not exist');
SELECT atk.allowed(atk.owner(902), format('SELECT public.cancel_order_line(%s, true)', o.id), 'setup: the cola taken off open bill ' || o.id_reservation || ' (PRODUCT_ON_OPEN_BILL)')
  FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
 WHERE o.id_business = 902 AND o.id_product = 5000 AND o.parent_order_id IS NULL AND NOT o.is_deleted AND NOT r.is_discharged;
SELECT atk.allowed(atk.owner(902), format($$SELECT public.record_write_off(gen_random_uuid(), %s, %s)$$, id, item_left), 'D22 setup: the cola left is written off (PRODUCT_HAS_STOCK)')
  FROM public.product_finish WHERE id_business = 902 AND id_product = 5000 AND item_left > 0;
UPDATE public.product SET is_deleted = true, deleted_at = now() WHERE id_business = 902 AND id = 5000;
SELECT atk.refused(atk.staff(902, 5003), $$SELECT public.set_product_description(5000, '{"en":"x"}')$$, 'NOT_FOUND', 'D22 a removed product');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.set_product_description(5001, %L)', jsonb_build_object('en', repeat('x', 121))),
  'DESCRIPTION_TOO_LONG', 'D22 121 characters');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.set_product_description(5001, %L)', d), 'INVALID_VALUE', 'D22 a description of ' || d)
  FROM unnest(ARRAY['"text"', '["x"]', '{"fr":"x"}', '{"en":5}', '{"en":null}']) d;
-- business isolation: business 902's staff with manage_menu cannot write 901's product of the same id (the ids repeat across businesses)
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.set_product_description(5001, '{"en":"902 only"}')$$, 'D22 allowed: 902 writes its own 5001');
SELECT is((SELECT description FROM public.product WHERE id_business = 901 AND id = 5001), NULL, 'D22 901''s product 5001 is untouched');

-- DATABASE IS THE GATE: the table refuses a bad description written straight in, past the function
SELECT throws_ok(format($$UPDATE public.product SET description = %L WHERE id_business = 901 AND id = 5001$$, jsonb_build_object('en', repeat('x', 121))),
  '23514', NULL, 'D22 a 121-character description written straight into the table');
SELECT throws_ok($$UPDATE public.product SET description = '{"fr":"x"}' WHERE id_business = 901 AND id = 5001$$, '23514', NULL, 'D22 an unknown language straight into the table');
SELECT throws_ok($$UPDATE public.product SET description = '{}' WHERE id_business = 901 AND id = 5001$$, '23514', NULL, 'D22 an empty object straight into the table');
SELECT lives_ok($$UPDATE public.product SET description = '{"ar":"لحم"}' WHERE id_business = 901 AND id = 5001$$, 'D22 a good one passes the table rule');

SELECT * FROM finish();
ROLLBACK;

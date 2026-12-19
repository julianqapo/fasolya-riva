-- sql_test/20_stock_flow.sql — supplier invoices and stock, as Riva's owner (all permissions):
-- receive, pay in another currency, return to the supplier, damage, correct a batch typed wrong,
-- and the attacks: overpaying a supplier, more damage than a batch holds, a batch on a prepared dish.
SELECT test.login(1, (SELECT id FROM public.staff WHERE id_business = 1 AND is_admin));
SET ROLE authenticated;
SELECT (public.create_invoice(gen_random_uuid(), 1000, 1000) ->> 'id_invoice')::bigint AS inv \gset
SELECT test.eq((SELECT inv_num FROM public.invoice WHERE id_business = 1 AND id = :inv), 2::bigint, 'second invoice gets number 2');
-- 24 cans for 18,000 typed as 240 for 1,800,000 (a typing mistake), then corrected (BATCH TOTAL RULE: the supplier's total)
SELECT (public.receive_stock(gen_random_uuid(), 1000, 240, 1800000, 'purchase', :inv) ->> 'id_product_finish')::bigint AS batch \gset
SELECT test.eq((SELECT total FROM public.invoice WHERE id_business = 1 AND id = :inv), 1800000::bigint, 'invoice total before the correction');
SELECT public.correct_batch(:batch, 24, 18000, 'typo');
SELECT test.eq((public.read_costs('batch', ARRAY[:batch]::bigint[]) -> 0 ->> 'cost')::numeric, 750::numeric, 'one can costs 750 (the owner reads it through read_costs, COST READ RULE)');
SELECT test.eq((SELECT total FROM public.invoice WHERE id_business = 1 AND id = :inv), 18000::bigint, 'invoice total after the correction');
SELECT test.eq((SELECT item_left FROM public.product_finish WHERE id_business = 1 AND id = :batch), 24.000, 'batch holds 24');
-- pay $10 (13,100 IQD) toward the 18,000 IQD invoice, then try to overpay
SELECT public.record_invoice_payment(gen_random_uuid(), :inv, 'payment', 10, 1000, 'card');
SELECT test.eq((SELECT amount_paid FROM public.invoice WHERE id_business = 1 AND id = :inv), 10::bigint, 'paid 10 IQD by card');
SELECT test.expect_error($$SELECT public.record_invoice_payment(gen_random_uuid(), $$ || :inv || $$, 'payment', 20000, 1000, 'card')$$, 'OVERPAY');
SELECT test.expect_error($$SELECT public.record_invoice_payment(gen_random_uuid(), $$ || :inv || $$, 'payment', 16000, 1000, 'cash')$$, 'INSUFFICIENT_FUNDS');
-- return 4 cans to the supplier: the invoice goes down by 4 x 750
SELECT public.record_return_to_supplier(gen_random_uuid(), :batch, 4);
SELECT test.eq((SELECT final_total FROM public.invoice WHERE id_business = 1 AND id = :inv), 15000::bigint, 'invoice lowered by the return');
SELECT test.eq((SELECT total_due FROM public.business_supplier_summary WHERE id_business = 1 AND id_supplier = 1000 AND id_currency = 1000),
  (SELECT SUM(final_total - amount_paid)::bigint FROM public.invoice WHERE id_business = 1 AND id_supplier = 1000), 'supplier owed = invoices');
-- damage: refused when more than the batch holds; then 2 cans broken and undone
SELECT test.expect_error($$SELECT public.record_damage(gen_random_uuid(), $$ || :batch || $$, 21)$$, 'INSUFFICIENT_STOCK');
SELECT (public.record_damage(gen_random_uuid(), :batch, 2) ->> 'id')::bigint AS mv \gset
SELECT public.cancel_movement(:mv);
SELECT test.expect_error($$SELECT public.cancel_movement($$ || :mv || $$)$$, 'ALREADY_CANCELLED');
SELECT test.eq((SELECT item_left FROM public.product_finish WHERE id_business = 1 AND id = :batch), 20.000, '24 − 4 returned = 20');
-- other attacks
SELECT test.expect_error($$SELECT public.receive_stock(gen_random_uuid(), 1001, 5, 100, 'purchase', 1000)$$, 'PRODUCT_IS_PREPARED');
SELECT test.expect_error($$SELECT public.receive_stock(gen_random_uuid(), 1000, 5, -100, 'purchase', 1000)$$, 'NEGATIVE_VALUE');
SELECT test.expect_error($$SELECT public.receive_stock(gen_random_uuid(), 1000, 5, 100, 'production')$$, 'BATCH_NEEDS_INVOICE');
SELECT test.expect_error($$SELECT public.correct_batch($$ || :batch || $$, 3, 2250)$$, 'BATCH_TOO_SMALL');
SELECT test.expect_error($$SELECT public.delete_unused_batch($$ || :batch || $$)$$, 'BATCH_HAS_MOVEMENTS');
-- "3 cartons for 10,000" on the paper: the invoice is 10,000 and paying exactly that goes through (before 0087: 9,999, OVERPAY)
SELECT (public.create_invoice(gen_random_uuid(), 1000, 1000) ->> 'id_invoice')::bigint AS inv3 \gset
SELECT public.receive_stock(gen_random_uuid(), 1000, 3, 10000, 'purchase', :inv3);
SELECT test.eq((SELECT final_total FROM public.invoice WHERE id_business = 1 AND id = :inv3), 10000::bigint, 'the invoice matches the paper');
SELECT public.record_invoice_payment(gen_random_uuid(), :inv3, 'payment', 10000, 1000, 'card');
SELECT test.eq((SELECT is_paid FROM public.invoice WHERE id_business = 1 AND id = :inv3), true, 'paid exactly, nothing left owed');
-- list_stock: the Inventory table, sorted, counted and paged by the database (TABLE READ RULE, 0124)
-- 55 more stock products, each with its own amount and cost, so a sort and a second page really have rows to order,
-- bought on one paper of their own (STOCK FROM AN INVOICE RULE, 0371)
SELECT (public.create_invoice(gen_random_uuid(), 1000, 1000) ->> 'id_invoice')::bigint AS inv_ls \gset
SELECT count(public.receive_stock(gen_random_uuid(),
         test.bought(1000, jsonb_build_object('en', 'Item ' || lpad(i::text, 2, '0'), 'ar', 'صنف ' || i, 'syr', '-', 'ku', '-'), 'kg'),
         (i % 7) + 1, ((i * 37) % 50 + 1) * 1000, 'purchase', :inv_ls))
  FROM generate_series(1, 55) i;
SELECT public.list_stock('all', '', 'name', false, 'en', 0) AS ls \gset
SELECT test.eq((:'ls'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.product WHERE id_business = 1 AND NOT is_prepared AND NOT is_deleted),
  'list_stock counts every stock product of the business, and no dish made to order');
SELECT test.eq(jsonb_array_length(:'ls'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 rows');
SELECT test.eq(jsonb_array_length(public.list_stock('all', '', 'name', false, 'en', 50) -> 'rows')::bigint, (:'ls'::jsonb ->> 'total')::numeric - 50,
  'the second page holds the rest');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_stock('all', '', 'value', true, 'en', 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_stock('all', '', 'value', true, 'en', 50) -> 'rows')) t), (:'ls'::jsonb ->> 'total')::numeric,
  'the two pages together hold every product once, even where values tie');
SELECT test.eq((SELECT (r ->> 'left')::numeric FROM jsonb_array_elements(:'ls'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = 1000),
  (SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000), 'a row shows what is left of the product');
SELECT test.eq((:'ls'::jsonb ->> 'costs_seen')::boolean, true, 'the owner sees the costs');
SELECT test.eq((:'ls'::jsonb ->> 'batches')::numeric, (SELECT count(*) FROM public.product_finish f JOIN public.product p ON p.id_business = f.id_business
  AND p.id = f.id_product WHERE f.id_business = 1 AND f.item_left > 0 AND NOT p.is_prepared AND NOT p.is_deleted), 'the footer counts every live batch');
-- the sort: ascending, then turned around; the next page starts where the first ended
SELECT test.eq((SELECT bool_and(a <= b) FROM (SELECT (r ->> 'left')::numeric a, lead((r ->> 'left')::numeric) OVER (ORDER BY o) b
  FROM jsonb_array_elements(public.list_stock('all', '', 'left', false, 'en', 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL), true,
  'sorted by what is left, smallest first');
SELECT test.eq((SELECT bool_and(a >= b) FROM (SELECT (r ->> 'value')::numeric a, lead((r ->> 'value')::numeric) OVER (ORDER BY o) b
  FROM jsonb_array_elements(public.list_stock('all', '', 'value', true, 'en', 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL), true,
  'sorted by value, largest first');
SELECT test.eq(public.list_stock('all', '', 'name', false, 'en', 1) -> 'rows' -> 0, public.list_stock('all', '', 'name', false, 'en', 0) -> 'rows' -> 1,
  'the page after one row starts at the second row');
SELECT test.eq(jsonb_array_length(public.list_stock('all', '', 'name', false, 'en', 100000) -> 'rows')::bigint, 0::bigint, 'past the end: no rows');
-- the filter and the search
SELECT test.eq((SELECT bool_and((r ->> 'left')::numeric > 0) FROM jsonb_array_elements(public.list_stock('in', '', 'name', false, 'en', 0) -> 'rows') r),
  true, 'in stock shows only products with something left');
SELECT test.eq((public.list_stock('all', '', 'name', false, 'en', 0) -> 'counts' ->> 'all')::numeric,
  (public.list_stock('in', '', 'name', false, 'en', 0) ->> 'total')::numeric + (public.list_stock('out', '', 'name', false, 'en', 0) ->> 'total')::numeric,
  'in stock and out of stock add up to all');
SELECT test.eq((SELECT bool_and(r -> 'name' ->> 'en' ILIKE '%' || substr((SELECT name ->> 'en' FROM public.product WHERE id_business = 1 AND id = 1000), 1, 3) || '%')
  FROM jsonb_array_elements(public.list_stock('all', substr((SELECT name ->> 'en' FROM public.product WHERE id_business = 1 AND id = 1000), 1, 3),
  'name', false, 'en', 0) -> 'rows') r), true, 'the search finds part of a name');
SELECT test.eq(jsonb_array_length(public.list_stock('all', '%', 'name', false, 'en', 0) -> 'rows')::bigint, 0::bigint, 'a % typed in the search is a plain character');
SELECT test.expect_error($$SELECT public.list_stock('all', '', 'price', false, 'en', 0)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.list_stock('all', '', 'name', false, 'en', -1)$$, 'INVALID_VALUE');
-- list_menu_products: the Menu table, sorted, counted and paged by the database (TABLE READ RULE, 0129)
SELECT public.list_menu_products(NULL, '', 'name', false, 'en', 0) AS lm \gset
SELECT test.eq((:'lm'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.product WHERE id_business = 1 AND NOT is_deleted),
  'list_menu_products counts every product of the business, dishes made here too');
SELECT test.eq(jsonb_array_length(:'lm'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 rows');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_menu_products(NULL, '', 'price', true, 'en', 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_menu_products(NULL, '', 'price', true, 'en', 50) -> 'rows')) t), (:'lm'::jsonb ->> 'total')::numeric,
  'the two pages hold every product once, even where prices tie');
SELECT test.eq((SELECT (r ->> 'price')::numeric FROM jsonb_array_elements(:'lm'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = 1000),
  (SELECT price FROM public.product_price WHERE id_business = 1 AND id_product = 1000), 'a row shows the product''s price');
SELECT test.eq((SELECT (r ->> 'locked')::boolean FROM jsonb_array_elements(:'lm'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = 1000), true,
  'cola has batches and sales: locked');
SELECT test.eq((SELECT bool_and(a <= b) FROM (SELECT (r ->> 'stock')::numeric a, lead((r ->> 'stock')::numeric) OVER (ORDER BY o) b
  FROM jsonb_array_elements(public.list_menu_products(NULL, '', 'stock', false, 'en', 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL), true,
  'sorted by stock, smallest first');
SELECT test.eq((public.list_menu_products(1000, '', 'name', false, 'en', 0) ->> 'total')::numeric,
  (SELECT count(*) FROM public.product WHERE id_business = 1 AND id_menu = 1000 AND NOT is_deleted), 'one section: only its products');
SELECT test.eq((public.list_menu_products(NULL, 'Item 0', 'name', false, 'en', 0) ->> 'total')::numeric, 9::bigint, 'the search finds part of a name');
SELECT test.eq((public.list_menu_products(NULL, '', 'cost', true, 'en', 0) ->> 'costs_seen')::boolean, true, 'the owner sees and sorts by kitchen cost');
SELECT test.expect_error($$SELECT public.list_menu_products(999999, '', 'name', false, 'en', 0)$$, 'NOT_FOUND');
SELECT test.expect_error($$SELECT public.list_menu_products(NULL, '', 'colour', false, 'en', 0)$$, 'INVALID_VALUE');
-- list_customers: the Customers table, sorted, counted and paged by the database (TABLE READ RULE, 0131); 55 customers, one owing
SELECT count(public.find_or_create_business_customer('Guest ' || lpad(i::text, 2, '0'), '0750' || lpad(i::text, 7, '0'))) FROM generate_series(1, 55) i;
SELECT public.list_customers('all', '', 'name', false, 0) AS lc \gset
SELECT test.eq((:'lc'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.business_customer WHERE id_business = 1 AND NOT is_deleted), 'list_customers counts every customer');
SELECT test.eq(jsonb_array_length(:'lc'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 customers');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_customers('all', '', 'debt', true, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_customers('all', '', 'debt', true, 50) -> 'rows')) t), (:'lc'::jsonb ->> 'total')::numeric,
  'the two pages hold every customer once, even where debts tie');
SELECT test.eq((SELECT bool_and(a >= b) FROM (SELECT (r ->> 'debt')::numeric a, lead((r ->> 'debt')::numeric) OVER (ORDER BY o) b
  FROM jsonb_array_elements(public.list_customers('all', '', 'debt', true, 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL), true, 'sorted by debt, largest first');
SELECT test.eq((public.list_customers('owe', '', 'name', false, 0) ->> 'total')::numeric,
  (SELECT count(*) FROM public.business_customer WHERE id_business = 1 AND NOT is_deleted AND debt > 0), 'Owe shows only those who owe');
SELECT test.eq((public.list_customers('all', '07500000012', 'name', false, 0) ->> 'total')::numeric, 1::bigint, 'the search finds a phone');
SELECT test.eq((public.list_customers('all', 'Guest 1', 'name', false, 0) ->> 'total')::numeric, 10::bigint, 'the search finds part of a name');
SELECT test.expect_error($$SELECT public.list_customers('all', '', 'colour', false, 0)$$, 'INVALID_VALUE');
-- list_suppliers: the Suppliers table, sorted, counted and paged by the database (TABLE READ RULE, 0132); 55 more suppliers
SELECT count(public.create_supplier(gen_random_uuid(), 'Farm ' || lpad(i::text, 2, '0'), 'farm' || i || '@example.test')) FROM generate_series(1, 55) i;
SELECT public.list_suppliers('', 'name', false, 0) AS ls2 \gset
SELECT test.eq((:'ls2'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.supplier WHERE id_business = 1 AND NOT is_deleted), 'list_suppliers counts every supplier');
SELECT test.eq(jsonb_array_length(:'ls2'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 suppliers');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_suppliers('', 'due', true, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_suppliers('', 'due', true, 50) -> 'rows')) t), (:'ls2'::jsonb ->> 'total')::numeric,
  'the two pages hold every supplier once, even where what is owed ties');
SELECT test.eq((SELECT (r ->> 'due')::numeric FROM jsonb_array_elements(public.list_suppliers('', 'due', true, 0) -> 'rows') r LIMIT 1),
  (SELECT max(d) FROM (SELECT sum(total_due_base) d FROM public.business_supplier_summary WHERE id_business = 1 GROUP BY id_supplier) t)::bigint,
  'sorted by what is owed, largest first');
SELECT test.eq((SELECT (r ->> 'invoices')::numeric FROM jsonb_array_elements(:'ls2'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = 1000),
  (SELECT count(*) FROM public.invoice WHERE id_business = 1 AND id_supplier = 1000), 'a row counts the supplier''s invoices');
SELECT test.eq((public.list_suppliers('farm1', 'name', false, 0) ->> 'total')::numeric, 11::bigint, 'the search finds part of an email');
SELECT test.expect_error($$SELECT public.list_suppliers('', 'colour', false, 0)$$, 'INVALID_VALUE');
-- list_stock_outs: one product's stock outs, newest first, 50 a page, counted (TABLE READ RULE, 0286)
SELECT public.list_stock_outs(1000, 0) AS so \gset
SELECT test.eq((SELECT (r ->> 'cancelled')::boolean FROM jsonb_array_elements(:'so'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = :mv), true,
  'the 2 cans broken and undone are listed as cancelled');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'so'::jsonb -> 'rows') r WHERE r ->> 'type' = 'returned_to_supplier'
  AND NOT (r ->> 'cancelled')::boolean) > 0, true, 'the 4 cans returned are listed');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'so'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint IN
  (SELECT id FROM public.product_finish_movement WHERE id_business = 1 AND (type = 'sold' OR id_reversed_movement IS NOT NULL))), 0::bigint,
  'no sale and no row that cancels one is listed');
-- 55 bags of flour used one at a time: two pages, newest first, each bag once
SELECT test.bought(1000, '{"en": "Flour", "ar": "طحين", "syr": "-", "ku": "-"}'::jsonb, 'kg') AS flour \gset
SELECT (public.receive_stock(gen_random_uuid(), :flour, 100, 50000, 'purchase', :inv_ls) ->> 'id_product_finish')::bigint AS fb \gset
SELECT count(public.record_consumption(gen_random_uuid(), :fb, 1)) FROM generate_series(1, 55);
SELECT public.list_stock_outs(:flour, 0) AS so2 \gset
SELECT test.eq((:'so2'::jsonb ->> 'total')::numeric, 55::numeric, 'every bag used is counted');
SELECT test.eq(jsonb_array_length(:'so2'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(:'so2'::jsonb -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_stock_outs(:flour, 50) -> 'rows')) t), 55::bigint, 'the two pages hold every bag once');
SELECT test.eq((:'so2'::jsonb -> 'rows' -> 0 ->> 'id')::bigint,
  (SELECT max(id) FROM public.product_finish_movement WHERE id_business = 1 AND id_product_finish = :fb), 'newest first');
SELECT test.expect_error($$SELECT public.list_stock_outs(1000, -1)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.list_stock_outs(1000, NULL)$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.list_stock_outs(999999, 0)$$, 'NOT_FOUND');
RESET ROLE;
-- Adam's waiter has no stock permission
SELECT test.login(2, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.record_damage(gen_random_uuid(), 1000, 1)$$, 'NO_PERMISSION');
RESET ROLE;

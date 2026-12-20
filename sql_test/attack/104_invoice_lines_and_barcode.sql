-- sql_test/attack/104_invoice_lines_and_barcode.sql — a supplier's whole paper in one go and a product's barcode (0323):
-- create_invoice_with_stock opens the invoice with every line on it, receive_stock_lines adds lines to an open one (both
-- through fn_receive_lines: known or new products, expiry, a barcode saved on the product), all or nothing;
-- set_product_barcode gives, changes or clears a product's code; the product table refuses a bad or a second code.
-- IL09 (0374): the same new product on two lines of one paper is one product with two batches. Fails before 0374: each
-- line made its own product.
-- Fails before 0323: every call below is unknown (the column and the functions did not exist).
-- Restaurant 901: menu 5000, cola (product 5000, finished), dish (5001, prepared), IQD 5000, USD 5001; staff 5003 has every
-- permission, 5001 'waiter' take_orders and take_payment, 5002 none. Al-Noor (supplier 5000) in 901 and in 902, the same ids.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a write straight into the tables, past every function: the error code it ends with, or 'saved' (then undone)
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;
-- create_invoice_with_stock for Al-Noor in IQD with no due day, with these lines
CREATE FUNCTION pg_temp.paper(p_lines text) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.create_invoice_with_stock(gen_random_uuid(), 5000, 5000, NULL, %L)', p_lines) $f$;
CREATE FUNCTION pg_temp.saffron(p_extra text DEFAULT '') RETURNS text LANGUAGE sql AS
  $f$ SELECT '{"name": {"en": "Saffron", "ar": "", "syr": "", "ku": ""}, "id_menu": 5000, "unit": "kg", "quantity": 50, "total": 30000' || p_extra || '}' $f$;

SELECT item_left AS cola0 FROM public.product WHERE id_business = 901 AND id = 5000 \gset
SELECT count(*) AS invoices0 FROM public.invoice WHERE id_business = 901 \gset

-- ── IL01 one paper: a known product with its expiry and barcode, and a new product, saved together ──
SELECT gen_random_uuid() AS k1 \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(%L, 5000, 5000, '2026-12-31', %L)$$, :'k1',
  '[{"id_product": 5000, "quantity": 10, "total": 20000, "expiry": "2027-03-01", "barcode": "6281234567890"},' || pg_temp.saffron() || ']')) AS r1 \gset
SELECT (:'r1'::jsonb ->> 'id_invoice')::bigint AS inv \gset
SELECT (:'r1'::jsonb -> 'batches' -> 1 ->> 'id_product')::bigint AS saffron \gset
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 901 AND id = :inv), '2026-12-31'::date, 'IL01 the invoice and its due day');
SELECT is((SELECT final_total FROM public.invoice WHERE id_business = 901 AND id = :inv), 50000::numeric, 'IL01 its total is the two lines: 20,000 + 30,000');
SELECT is((SELECT count(*) FROM public.product_finish WHERE id_business = 901 AND id_invoice = :inv), 2::bigint, 'IL01 two batches');
SELECT is((SELECT expiry_date FROM public.product_finish WHERE id_business = 901 AND id = (:'r1'::jsonb -> 'batches' -> 0 ->> 'id_product_finish')::bigint),
  '2027-03-01'::date, 'IL01 the cola batch keeps its expiry');
SELECT is((SELECT item_left FROM public.product WHERE id_business = 901 AND id = 5000), :cola0 + 10, 'IL01 the cola stock grew by 10');
SELECT is((SELECT barcode FROM public.product WHERE id_business = 901 AND id = 5000), '6281234567890', 'IL01 the barcode is saved on the cola');
SELECT is((SELECT name ->> 'en' || ' ' || unit || ' ' || is_prepared || ' ' || item_left FROM public.product WHERE id_business = 901 AND id = :saffron),
  'Saffron kg false 50.000', 'IL01 the new product: its name, unit, kept in stock, 50 kg in stock');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = :saffron AND action = 'insert'),
  1::bigint, 'IL01 the new product has its Log row');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = 5000 AND details ->> 'barcode' = '6281234567890'),
  1::bigint, 'IL01 the barcode has its Log row');
-- REQUEST KEY RULE: Try again answers the same and saves nothing more
SELECT is((atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(%L, 5000, 5000, '2026-12-31', %L)$$, :'k1',
  '[{"id_product": 5000, "quantity": 10, "total": 20000, "expiry": "2027-03-01", "barcode": "6281234567890"},' || pg_temp.saffron() || ']')) ->> 'id_invoice')::bigint,
  :inv::bigint, 'IL01 Try again: the same invoice');
SELECT is((SELECT count(*) FROM public.invoice WHERE id_business = 901), :invoices0::bigint + 1, 'IL01 Try again: no second invoice');
SELECT is((SELECT count(*) FROM public.product WHERE id_business = 901 AND name ->> 'en' = 'Saffron'), 1::bigint, 'IL01 Try again: no second saffron');

-- ── IL02 all or nothing: a wrong last line saves no invoice, no product, no batch and no barcode ──
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[' || pg_temp.saffron(', "barcode": "SAFF-2"') || ', {"id_product": 5001, "quantity": 1, "total": 1}]'),
  'PRODUCT_IS_PREPARED', 'IL02 a new product, then a dish made in the kitchen');
SELECT is((SELECT count(*) FROM public.product WHERE id_business = 901 AND barcode = 'SAFF-2'), 0::bigint, 'IL02 no product was made');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": ' || :saffron || ', "quantity": 1, "total": 1, "barcode": "SAFF-1"}, {"id_product": 5000, "quantity": 0, "total": 1}]'),
  'NEGATIVE_VALUE', 'IL02 a barcode on line 1, a quantity of 0 on line 2');
SELECT is((SELECT barcode FROM public.product WHERE id_business = 901 AND id = :saffron), NULL, 'IL02 the barcode of line 1 was not kept');

-- ── IL03 refused, nothing saved: every bad shape ──
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper(x), 'INVALID_VALUE', 'IL03 lines ' || x)
  FROM unnest(ARRAY['[]', '{}', 'null', '"x"', '[1]',
    '[{"id_product": 5000, "quantity": 1, "total": 1, "price": 1}]',                              -- an extra key
    '[{"id_product": 5000, "quantity": "1", "total": 1}]',                                        -- a number as text
    '[{"id_product": 5000, "quantity": 1}]',                                                      -- no total
    '[{"id_product": 5000.5, "quantity": 1, "total": 1}]',                                        -- half a product
    '[{"id_product": 5000, "name": {"en": "x", "ar": "", "syr": "", "ku": ""}, "id_menu": 5000, "unit": "kg", "quantity": 1, "total": 1}]',   -- both
    '[{"name": {"en": "x", "ar": "", "syr": "", "ku": ""}, "id_menu": 5000, "unit": "box", "quantity": 1, "total": 1}]',   -- a unit not on the list
    '[{"name": {"en": "x", "ar": "", "syr": "", "ku": ""}, "unit": "kg", "quantity": 1, "total": 1}]',                      -- no section
    '[{"name": {"en": "x"}, "id_menu": 5000, "unit": "kg", "quantity": 1, "total": 1}]',                                   -- one language
    '[{"id_product": 5000, "quantity": 1, "total": 1, "expiry": "2027-02-30"}]',                 -- no such day
    '[{"id_product": 5000, "quantity": 1, "total": 1, "expiry": "tomorrow"}]',
    '[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": 6281234567890}]']) x;           -- a code as a number
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[' || string_agg('{"id_product": 5000, "quantity": 1, "total": 1}', ',') || ']'),
  'INVALID_VALUE', 'IL03 101 lines') FROM generate_series(1, 101);
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"name": {"en": "", "ar": "", "syr": "", "ku": ""}, "id_menu": 5000, "unit": "kg", "quantity": 1, "total": 1}]'),
  'NAME_REQUIRED', 'IL03 a new product with no name');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": -1, "total": 1}]'), 'NEGATIVE_VALUE', 'IL03 a quantity below 0');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": -1}]'), 'NEGATIVE_VALUE', 'IL03 a total below 0');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1e20, "total": 1}]'), 'NUMBER_TOO_BIG', 'IL03 a quantity too big');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": "a b"}]'), 'BARCODE_INVALID', 'IL03 a barcode with a space');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": "12"}]'), 'BARCODE_INVALID', 'IL03 a barcode of 2');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), 5000, 5000, '2260-01-01', %L)$$,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'INVALID_VALUE', 'IL03 a due day of 2260');

-- ── IL04 refused: products and rows that are not there, or not this business's ──
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 987654321, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 no such product');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"name": {"en": "x", "ar": "", "syr": "", "ku": ""}, "id_menu": 987654321, "unit": "kg", "quantity": 1, "total": 1}]'),
  'NOT_FOUND', 'IL04 a new product in no such section');
SELECT atk.refused(atk.staff(902, 5003), pg_temp.paper('[{"id_product": ' || :saffron || ', "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 902 receives 901''s saffron');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), 987654321, 5000, NULL, %L)$$,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 no such supplier');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), 5000, 987654321, NULL, %L)$$,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 no such currency');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.receive_stock_lines(gen_random_uuid(), 987654321, %L)$$,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 lines on no such invoice');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.receive_stock_lines(gen_random_uuid(), %s, %L)$$, :inv,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL04 902 adds lines to 901''s invoice');
-- BUSINESS ISOLATION: 902's cola (the same id 5000) has no barcode, and 902 may give it the same code as 901's
SELECT is((SELECT barcode FROM public.product WHERE id_business = 902 AND id = 5000), NULL, 'IL04 902''s cola has no barcode');
SELECT atk.allowed(atk.staff(902, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": "6281234567890"}]'),
  'IL04 allowed: 902 gives its own cola the same code');

-- ── IL05 who may: receive_stock for lines, and manage_menu too for a new product ──
SELECT atk.refused(atk.staff(901, 5001), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NO_PERMISSION', 'IL05 a waiter');
SELECT atk.refused(atk.staff(901, 5004), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'STAFF_INACTIVE', 'IL05 a suspended login');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NO_PERMISSION', 'IL05 a customer');
SELECT id AS p_receive FROM public.access_list WHERE code = 'receive_stock' \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_staff_permission(5002, %s, true)', :p_receive), 'IL05 setup: 5002 may receive stock');
SELECT atk.allowed(atk.staff(901, 5002), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'IL05 allowed: receive_stock, a known product');
SELECT atk.refused(atk.staff(901, 5002), pg_temp.paper('[' || pg_temp.saffron() || ']'), 'NO_PERMISSION', 'IL05 receive_stock alone adds a new product');
SELECT atk.allowed(atk.owner(901), pg_temp.paper('[' || pg_temp.saffron() || ']'), 'IL05 allowed: the owner adds a new product');

-- ── IL06 barcodes: one product per code, never replaced on a paper; set_product_barcode changes and clears ──
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": ' || :saffron || ', "quantity": 1, "total": 1, "barcode": "6281234567890"}]'),
  'BARCODE_TAKEN', 'IL06 the cola''s code given to the saffron');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": "999999"}]'),
  'PRODUCT_HAS_BARCODE', 'IL06 another code on the cola, which has one');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[' || pg_temp.saffron(', "barcode": "6281234567890"') || ']'),
  'BARCODE_TAKEN', 'IL06 a new product with the cola''s code');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": ' || :saffron || ', "quantity": 1, "total": 1, "barcode": "777"}, '
  || pg_temp.saffron(', "barcode": "777"') || ']'), 'BARCODE_TAKEN', 'IL06 two lines give one code to two products');
SELECT atk.allowed(atk.staff(901, 5003), pg_temp.paper('[{"id_product": 5000, "quantity": 1, "total": 1, "barcode": "6281234567890"}, '
  || '{"id_product": 5000, "quantity": 2, "total": 2, "barcode": "6281234567890"}]'), 'IL06 allowed: the cola''s own code again, on two lines');
SELECT is(pg_temp.direct($$UPDATE public.product SET barcode = '6281234567890' WHERE id_business = 901 AND id = $$ || :saffron), '23505',
  'IL06 a second product with the code, written straight into the table');
SELECT is(pg_temp.direct($$UPDATE public.product SET barcode = 'a b' WHERE id_business = 901 AND id = $$ || :saffron), '23514',
  'IL06 a code with a space, written straight into the table');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_product_barcode(%s, '6281234567890')$$, :saffron), 'BARCODE_TAKEN', 'IL06 set_product_barcode: the cola''s code');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_product_barcode(%s, 'x y')$$, :saffron), 'BARCODE_INVALID', 'IL06 set_product_barcode: a space');
SELECT atk.refused(atk.staff(901, 5002), format($$SELECT public.set_product_barcode(%s, '12345')$$, :saffron), 'NO_PERMISSION', 'IL06 set_product_barcode without manage_menu');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.set_product_barcode(%s, '12345')$$, :saffron), 'NOT_FOUND', 'IL06 set_product_barcode on another business''s');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_barcode(5000, NULL)$$, 'IL06 allowed: the cola''s code cleared');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_product_barcode(%s, ' 6281234567890 ')$$, :saffron), 'IL06 allowed: the code moved to the saffron');
SELECT is((SELECT barcode FROM public.product WHERE id_business = 901 AND id = :saffron), '6281234567890', 'IL06 saved without the spaces');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = :saffron \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_product_barcode(%s, '6281234567890')$$, :saffron), 'IL06 allowed: the same code again');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = :saffron), :logs::bigint, 'IL06 the same code writes no Log row');
-- a removed product frees its code
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_write_off(gen_random_uuid(), %s, %s)$$, id, item_left), 'IL06 setup: the saffron left is written off (PRODUCT_HAS_STOCK)')
  FROM public.product_finish WHERE id_business = 901 AND id_product = :saffron AND item_left > 0;
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_product(%s, 5000, '{"en":"Saffron","ar":"","syr":"","ku":""}', 'kg', false, true, true)$$, :saffron),
  'IL06 setup: the saffron removed');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_barcode(5000, '6281234567890')$$, 'IL06 allowed: the code of a removed product given to the cola');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[{"id_product": ' || :saffron || ', "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL06 a removed product received');

-- ── IL08 the Menu table shows the code and finds a product by it (0324); another business finds only its own ──
SELECT is(atk.val(atk.staff(901, 5003), $$SELECT public.list_menu_products(NULL, '6281234567890', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ->> 'id',
  '5000', 'IL08 a scanned code in Menu''s search finds the cola');
SELECT is(atk.val(atk.staff(901, 5003), $$SELECT public.list_menu_products(NULL, '6281234567890', 'name', false, 'en', 0)$$) -> 'rows' -> 0 ->> 'barcode',
  '6281234567890', 'IL08 the row carries its barcode');
-- Adam gave his own cola the same code (IL04): his search finds his one row, never Riva's saffron (its code was Riva's own once)
SELECT is(atk.val(atk.staff(902, 5003), $$SELECT public.list_menu_products(NULL, '6281234567890', 'name', false, 'en', 0)$$) ->> 'total',
  '1', 'IL08 Adam''s search finds only his own cola');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.set_product_barcode(5001, 'RIVA-ONLY-1')$$, 'IL08 setup: a code only Riva uses');
SELECT is(atk.val(atk.staff(901, 5003), $$SELECT public.list_menu_products(NULL, 'RIVA-ONLY', 'name', false, 'en', 0)$$) ->> 'total',
  '1', 'IL08 Riva finds it by part of the code');
SELECT is(atk.val(atk.staff(902, 5003), $$SELECT public.list_menu_products(NULL, 'RIVA-ONLY', 'name', false, 'en', 0)$$) ->> 'total',
  '0', 'IL08 Adam searching a code only Riva uses finds nothing');

-- ── IL07 receive_stock_lines adds to an open invoice; a removed supplier's invoice takes nothing ──
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.receive_stock_lines(gen_random_uuid(), %s, %L)$$, :inv,
  '[{"id_product": 5000, "quantity": 5, "total": 10000}]'), 'IL07 allowed: one more line on the paper');
SELECT is((SELECT final_total FROM public.invoice WHERE id_business = 901 AND id = :inv), 60000::numeric, 'IL07 the invoice''s total follows');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.receive_stock_lines(gen_random_uuid(), %s, %L)$$, :inv, x), 'INVALID_VALUE',
  'IL07 receive_stock_lines with lines ' || x)
  FROM unnest(ARRAY['[]', 'null', '[{"id_product": 5000, "quantity": 1, "total": 1, "cost": 1}]', '[{"id_product": 5000, "quantity": 1}]']) x;
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.receive_stock_lines(gen_random_uuid(), %s, %L)$$, :inv,
  '[{"id_product": 5000, "quantity": 5, "total": 10000}]'), 'NO_PERMISSION', 'IL07 a waiter');
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Old Dairy', NULL)$$) ->> 'id')::bigint AS old \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), %s, 5000, NULL, %L)$$, :old,
  '[{"id_product": 5000, "quantity": 1, "total": 0}]')) ->> 'id_invoice')::bigint AS oi \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_supplier(%s, 'Old Dairy', NULL, true, true)$$, :old), 'IL07 setup: Old Dairy removed');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.receive_stock_lines(gen_random_uuid(), %s, %L)$$, :oi,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'SUPPLIER_REMOVED', 'IL07 lines on a removed supplier''s invoice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), %s, 5000, NULL, %L)$$, :old,
  '[{"id_product": 5000, "quantity": 1, "total": 1}]'), 'NOT_FOUND', 'IL07 a new paper for a removed supplier');

-- ── IL09 the same new product on two lines of one paper is ONE product with two batches (0374) ──
-- Riva's first Basmati rice: 10 kg expiring in March, 10 kg in June (typed with other capitals and spaces), the box's code
-- on both lines; the same name sold by the piece and a Jasmine rice are other products
CREATE FUNCTION pg_temp.rice(p_name text, p_unit text, p_qty numeric, p_extra text DEFAULT '') RETURNS text LANGUAGE sql AS
  $f$ SELECT format('{"name": {"en": %s, "ar": "", "syr": "", "ku": ""}, "id_menu": 5000, "unit": "%s", "quantity": %s, "total": 20000%s}',
        to_jsonb(p_name), p_unit, p_qty, p_extra) $f$;
SELECT atk.val(atk.staff(901, 5003), pg_temp.paper('[' || pg_temp.rice('Basmati rice', 'kg', 10, ', "expiry": "2027-03-01", "barcode": "RICE-10KG"') || ','
  || pg_temp.rice(' basmati RICE ', 'kg', 10, ', "expiry": "2027-06-01", "barcode": "RICE-10KG"') || ','
  || pg_temp.rice('Basmati rice', 'piece', 3) || ',' || pg_temp.rice('Jasmine rice', 'kg', 5) || ']')) AS r9 \gset
SELECT (:'r9'::jsonb -> 'batches' -> 0 ->> 'id_product')::bigint AS rice \gset
SELECT is(:'r9'::jsonb -> 'batches' -> 1 ->> 'id_product', :'rice', 'IL09 the second line is on the first line''s product');
SELECT is((SELECT count(*) FROM public.product WHERE id_business = 901 AND lower(btrim(name ->> 'en')) = 'basmati rice' AND unit = 'kg'),
  1::bigint, 'IL09 one Basmati rice by the kilo, not two');
SELECT is((SELECT name ->> 'en' || ' ' || item_left || ' ' || barcode FROM public.product WHERE id_business = 901 AND id = :rice),
  'Basmati rice 20.000 RICE-10KG', 'IL09 the first line''s name, 20 kg in stock, the box''s code');
SELECT is((SELECT string_agg(quantity || ' ' || expiry_date, ', ' ORDER BY id) FROM public.product_finish WHERE id_business = 901 AND id_product = :rice),
  '10.000 2027-03-01, 10.000 2027-06-01', 'IL09 its two batches, each with its own expiry');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'product' AND record_id = :rice AND action = 'insert'),
  1::bigint, 'IL09 the product has one Log row');
SELECT isnt(:'r9'::jsonb -> 'batches' -> 2 ->> 'id_product', :'rice', 'IL09 the same name by the piece is another product');
SELECT isnt(:'r9'::jsonb -> 'batches' -> 3 ->> 'id_product', :'rice', 'IL09 Jasmine rice is another product');
SELECT is((SELECT final_total FROM public.invoice WHERE id_business = 901 AND id = (:'r9'::jsonb ->> 'id_invoice')::bigint), 80000::numeric,
  'IL09 the invoice''s total is the four lines');
-- a second line of the same new product with another code is refused like a product that has its code, and saves nothing
SELECT atk.refused(atk.staff(901, 5003), pg_temp.paper('[' || pg_temp.rice('Brown rice', 'kg', 1, ', "barcode": "BROWN-1"') || ','
  || pg_temp.rice('Brown rice', 'kg', 1, ', "barcode": "BROWN-2"') || ']'), 'PRODUCT_HAS_BARCODE', 'IL09 two codes for one new product');
-- another section is another product: a second section in use, the same name and unit
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Dry store","ar":"","syr":"","ku":""}')$$) ->> 'id')::bigint AS dry \gset
SELECT atk.val(atk.staff(901, 5003), pg_temp.paper('[' || pg_temp.rice('Red rice', 'kg', 1) || ','
  || replace(pg_temp.rice('Red rice', 'kg', 1), '"id_menu": 5000', '"id_menu": ' || :dry) || ']')) AS r9b \gset
SELECT isnt(:'r9b'::jsonb -> 'batches' -> 0 ->> 'id_product', :'r9b'::jsonb -> 'batches' -> 1 ->> 'id_product', 'IL09 the same name in another section is another product');

SELECT is(atk.drift(), '', 'IL01-IL09 every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

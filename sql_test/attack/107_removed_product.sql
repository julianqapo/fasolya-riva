-- sql_test/attack/107_removed_product.sql — REMOVED PRODUCT RULE (0346): a product is removed only once nothing of it is left
-- in stock (PRODUCT_HAS_STOCK), by update_product and by the product table itself; and nothing puts stock back on a removed
-- product (PRODUCT_REMOVED): a loss cancelled, a line cancelled, items brought back, a batch made or corrected up. Only the
-- nightly recount is let through.
-- Fails before 0346: RP01-RP03 were saved (Cola removed with cans left, out of reach of every screen), and so were RP05-RP08
-- (cans back in stock on a product no screen shows).
-- Restaurant 901: cola (product 5000, batches 5000 and 5001), one cola on each open bill 5000 and 5001; staff 5003 has every
-- permission, 5001 'waiter' no manage_menu.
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
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;
CREATE FUNCTION pg_temp.remove(p_id bigint, p_prepared boolean DEFAULT false) RETURNS text LANGUAGE sql AS $f$
  SELECT format($$SELECT public.update_product(%s, 5000, '{"en":"Gone","ar":"-","syr":"-","ku":"-"}', %L, %L, false, true)$$,
    p_id, CASE WHEN p_prepared THEN 'portion' ELSE 'piece' END, p_prepared) $f$;

-- RP01 refused, nothing saved: removed with cans left
SELECT atk.refused(atk.staff(901, 5003), pg_temp.remove(5000), 'PRODUCT_HAS_STOCK', 'RP01 Cola removed with cans left');
SELECT atk.refused(atk.owner(901), pg_temp.remove(5000), 'PRODUCT_HAS_STOCK', 'RP01 the owner too');
-- RP02 a login without manage_menu is refused before anything is read
SELECT atk.refused(atk.staff(901, 5001), pg_temp.remove(5000), 'NO_PERMISSION', 'RP02 a waiter removes Cola');
-- RP03 the same removal written straight into the table, past the function
SELECT is(pg_temp.direct('UPDATE public.product SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = 5000'),
  'PRODUCT_HAS_STOCK', 'RP03 the removal written straight into the product table');
-- RP04 allowed while it stays: renamed and turned off with cans left
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.update_product(5000, 5000, '{"en":"Cola 330","ar":"-","syr":"-","ku":"-"}', 'piece', false, false, false)$$,
  'RP04 allowed: turned off with cans left');

-- a closed, paid bill with 1 cola for the return (RP06), then every can left is recorded damaged and Cola is removed at 0
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.update_product(5000, 5000, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false, true, false)$$, 'setup: sold again');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5001, 1500, 5000, 'cash')$$, 'setup: bill 5001 paid');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001)$$, 'setup: bill 5001 closed');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_damage(gen_random_uuid(), %s, %s)$$, id, item_left), 'setup: the cans left are damaged')
  FROM public.product_finish WHERE id_business = 901 AND id_product = 5000 AND item_left > 0;
SELECT (SELECT max(id) FROM public.product_finish_movement WHERE id_business = 901 AND type = 'damaged') AS loss,
       (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND NOT is_deleted) AS open_line,
       (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5001 AND NOT is_deleted) AS sold_line \gset
-- RP04 refused since 0352: none left, but one is on open bill 5000 (the owner too, and straight in the table)
SELECT atk.refused(atk.staff(901, 5003), pg_temp.remove(5000), 'PRODUCT_ON_OPEN_BILL', 'RP04 Cola removed while its last can is on an open bill');
SELECT is(pg_temp.direct('UPDATE public.product SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = 5000'),
  'PRODUCT_ON_OPEN_BILL', 'RP04 the same written straight into the product table');
-- RP05-RP08 run on a product removed before 0352, still on an open bill
ALTER TABLE public.product DISABLE TRIGGER trg_product_removed_has_no_stock;
SELECT atk.allowed(atk.staff(901, 5003), pg_temp.remove(5000), 'RP05 setup: removed as before 0352');
ALTER TABLE public.product ENABLE TRIGGER trg_product_removed_has_no_stock;
SELECT is((SELECT is_deleted AND item_left = 0 FROM public.product WHERE id_business = 901 AND id = 5000), true, 'RP05 Cola is removed at 0');

-- RP05 refused, nothing saved: a loss cancelled, with and without a key
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.cancel_movement(%s)', :loss), 'PRODUCT_REMOVED', 'RP05 the damage cancelled');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_movement(%s, 'mistake', gen_random_uuid())$$, :loss), 'PRODUCT_REMOVED',
  'RP05 the same with a request key: no key is kept, so a later try is not "already saved"');
-- RP06 refused: items of a closed bill brought back, to stock or broken; the money alone still goes back
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), 5001, '[{"id_reservation_order":%s,"quantity":1}]', true, 'cash', 'brought back')$$, :sold_line),
  'PRODUCT_REMOVED', 'RP06 a can of a closed bill brought back to stock');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), 5001, '[{"id_reservation_order":%s,"quantity":1}]', false, 'cash', 'broken')$$, :sold_line),
  'PRODUCT_REMOVED', 'RP06 the same can brought back broken');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.refund_bill(gen_random_uuid(), 5001, 500, 'cash', 'went flat')$$, 'RP06 allowed: money back without the item');
-- RP07 refused: a line of an open bill cancelled, put back or wasted
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.cancel_order_line(%s, false)', :open_line), 'PRODUCT_REMOVED', 'RP07 its line cancelled, put back');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.cancel_order_line(%s, true)', :open_line), 'PRODUCT_REMOVED', 'RP07 its line cancelled, wasted');
-- RP08 refused: new stock for it
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.correct_batch(5000, 50, 5250)', 'PRODUCT_REMOVED', 'RP08 its batch corrected up');
SELECT ok(atk.run(atk.staff(901, 5003), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 5, 5000, 'production')$$) IN ('NOT_FOUND', 'PRODUCT_REMOVED'), 'RP08 a batch made of it');
SELECT is(pg_temp.direct($$INSERT INTO public.product_finish (id_business, id_product, source, quantity, item_left, cost, cost_base) VALUES (901, 5000, 'production', 5, 0, 100, 0)$$),
  'PRODUCT_REMOVED', 'RP08 a batch of it inserted straight into the table');
SELECT is((SELECT item_left FROM public.product WHERE id_business = 901 AND id = 5000), 0::numeric, 'RP05-RP08 still nothing in stock');

-- RP09 the nightly recount writes the true values whatever they are
SELECT set_config('app.reconcile', 'on', true);
SELECT is(pg_temp.direct('UPDATE public.product_finish SET item_left = 3 WHERE id_business = 901 AND id = 5000'), 'saved', 'RP09 allowed: the nightly recount (app.reconcile)');
SELECT set_config('app.reconcile', '', true);

-- RP10 a dish made in the kitchen has no stock: removed while on an open bill, its line is still cancelled
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":1}]')$$, 'RP10 setup: the dish on bill 5000');
SELECT (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND id_product = 5001 AND NOT is_deleted) AS dish \gset
SELECT atk.allowed(atk.staff(901, 5003), pg_temp.remove(5001, true), 'RP10 allowed: the dish removed');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.cancel_order_line(%s, true)', :dish), 'RP10 allowed: its line cancelled');

-- RP11 another business's cola with the same id is untouched (BUSINESS ISOLATION)
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 750, 'production')$$, 'RP11 allowed: 902''s cola still takes stock');
SELECT is((SELECT is_deleted FROM public.product WHERE id_business = 902 AND id = 5000), false, 'RP11 902''s cola is still on its menu');

-- RP12 (0352) in 903: refused while on two open bills; allowed once it is off one and the other is closed
SELECT atk.allowed(atk.staff(903, 5003), format($$SELECT public.record_damage(gen_random_uuid(), %s, %s)$$, id, item_left), 'RP12 setup: none left')
  FROM public.product_finish WHERE id_business = 903 AND id_product = 5000 AND item_left > 0;
SELECT atk.allowed(atk.staff(903, 5003), format('SELECT public.cancel_order_line(%s, true)', id), 'RP12 setup: off bill 5000, wasted')
  FROM public.reservation_order WHERE id_business = 903 AND id_reservation = 5000;
SELECT atk.refused(atk.staff(903, 5003), pg_temp.remove(5000), 'PRODUCT_ON_OPEN_BILL', 'RP12 still on open bill 5001');
SELECT atk.allowed(atk.staff(903, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5001, 1500, 5000, 'cash')$$, 'RP12 setup: bill 5001 paid');
SELECT atk.allowed(atk.staff(903, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001)$$, 'RP12 setup: bill 5001 closed');
SELECT atk.allowed(atk.staff(903, 5003), pg_temp.remove(5000), 'RP12 allowed: on no open bill and none left');
SELECT * FROM finish();
ROLLBACK;

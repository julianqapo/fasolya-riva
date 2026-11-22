-- sql_test/attack/06_stock.sql — category H: stock can never go below 0, sales take the batch that expires first,
-- and every stock change can be undone exactly once. Business 902 (clinic), cola 5000:
-- batch 5001 (3, expires tomorrow) gave 2 to the two seeded bills, so 1 left; batch 5000 (7, no expiry) untouched.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.left_of(p_batch bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT item_left FROM public.product_finish WHERE id_business = 902 AND id = p_batch $$;
CREATE FUNCTION pg_temp.stock_ok() RETURNS boolean LANGUAGE sql AS $$
  SELECT bool_and(p.item_left = COALESCE((SELECT sum(f.item_left) FROM public.product_finish f WHERE f.id_business = p.id_business AND f.id_product = p.id), 0))
    FROM public.product p WHERE p.id_business BETWEEN 901 AND 904 AND NOT p.is_prepared $$;

SELECT is(pg_temp.left_of(5001), 1.000, 'H02 setup: the earliest-expiring batch gave first (1 left of 3)');
SELECT is(pg_temp.left_of(5000), 7.000, 'H02 setup: the other batch is untouched');

-- H02: more than is in stock; a sale split over two batches
SELECT atk.refused(atk.staff(902, 5001), 'SELECT public.place_order_line(gen_random_uuid(), 5000, 5000, 9)', 'INSUFFICIENT_STOCK', 'H02 sell 9 when 8 are left');
SELECT atk.allowed(atk.staff(902, 5001), 'SELECT public.place_order_line(gen_random_uuid(), 5000, 5000, 2)', 'H02 allowed: sell 2');
SELECT is(pg_temp.left_of(5001) || '/' || pg_temp.left_of(5000), '0.000/6.000', 'H02 the 2 came 1 from the expiring batch, 1 from the other');
SELECT ok(pg_temp.stock_ok(), 'H02 every product''s stock = the sum of its batches');

-- H03: a loss bigger than the batch holds
SELECT atk.refused(atk.owner(902), f, 'INSUFFICIENT_STOCK', 'H03 ' || split_part(f, '(', 1) || ' 7 from a batch of 6') FROM unnest(ARRAY[
  'SELECT public.record_damage(gen_random_uuid(), 5000, 7)', 'SELECT public.record_write_off(gen_random_uuid(), 5000, 7)',
  'SELECT public.record_consumption(gen_random_uuid(), 5000, 7)', 'SELECT public.record_return_to_supplier(gen_random_uuid(), 5000, 7)']) f;
SELECT atk.refused(atk.owner(902), 'SELECT public.record_damage(gen_random_uuid(), 5001, 1)', 'INSUFFICIENT_STOCK', 'H03 damage 1 from an empty batch');

-- H04: a batch made in house goes back to no supplier
SELECT (atk.val(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 600, 'production', NULL)$$) ->> 'id_product_finish') AS prod_batch \gset
SELECT ok(atk.run(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :prod_batch)) <> 'ok',
  'H04 return a production batch to a supplier');
SELECT ok(atk.run(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 600, 'purchase', NULL)$$) <> 'ok',
  'H04 a purchase without its invoice');

-- H05: undo a movement once; never undo a sale through the stock screen
SELECT (atk.val(atk.owner(902), 'SELECT public.record_damage(gen_random_uuid(), 5000, 1)') ->> 'id') AS dmg \gset
SELECT atk.allowed(atk.owner(902), format($$SELECT public.cancel_movement(%s, 'found it')$$, :dmg), 'H05 allowed: undo the damage');
SELECT atk.refused(atk.owner(902), format($$SELECT public.cancel_movement(%s, 'again')$$, :dmg), 'ALREADY_CANCELLED', 'H05 undo the same damage twice');
SELECT atk.refused(atk.owner(902), format($$SELECT public.cancel_movement(%s, 'undo the undo')$$,
  (SELECT max(id) FROM public.product_finish_movement WHERE id_business = 902 AND id_reversed_movement = :dmg)), 'ALREADY_A_REVERSAL', 'H05 undo the undo');
SELECT ok(atk.run(atk.owner(902), format($$SELECT public.cancel_movement(%s, 'x')$$,
  (SELECT min(id) FROM public.product_finish_movement WHERE id_business = 902 AND type = 'sold'))) <> 'ok', 'H05 undo a sale from the stock screen');
SELECT is(pg_temp.left_of(5000), 6.000, 'H05 the batch is back to 6 after damage + undo');

-- H06: correct a batch below what already left it
SELECT atk.refused(atk.owner(902), $$SELECT public.correct_batch(5001, 1, 800, 'recount')$$, 'BATCH_TOO_SMALL', 'H06 batch 5001 corrected to 1 when 3 left it');
SELECT atk.allowed(atk.owner(902), $$SELECT public.correct_batch(5001, 3, 900, 'supplier price was 900')$$, 'H06 allowed: same quantity, new cost');

-- H10: a cost correction changes the profit of old lines, never what the customer paid
SELECT is((SELECT count(*) FROM public.reservation_order o WHERE o.id_business = 902 AND o.id_product_finish = 5001 AND o.price_buy <> 900), 0::bigint,
  'H10 the lines from batch 5001 now cost 900');
SELECT is((SELECT count(*) FROM public.reservation_order o WHERE o.id_business = 902 AND o.id_product_finish = 5001 AND o.price_sell <> 1500), 0::bigint,
  'H10 their price stays 1,500');

-- H07: a batch something left cannot be deleted
SELECT atk.refused(atk.owner(902), 'SELECT public.delete_unused_batch(5000)', 'BATCH_HAS_MOVEMENTS', 'H07 delete a batch with movements');
SELECT atk.allowed(atk.owner(902), format('SELECT public.delete_unused_batch(%s)', :prod_batch), 'H07 allowed: delete the untouched production batch');

-- H08: receiving stock on a dish, or at a negative cost
SELECT atk.refused(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5001, 1, 100, 'production', NULL)$$, 'PRODUCT_IS_PREPARED', 'H08 stock for a dish');
SELECT ok(atk.run(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, -1, 'purchase', 5000)$$) <> 'ok', 'H08 a negative cost');

-- H09: a line cancelled once; its stock comes back once
SELECT (SELECT max(id) FROM public.reservation_order WHERE id_business = 902 AND id_reservation = 5000 AND parent_order_id IS NOT NULL) AS child,
       (SELECT max(id) FROM public.reservation_order WHERE id_business = 902 AND id_reservation = 5000 AND id IN (SELECT parent_order_id FROM public.reservation_order WHERE id_business = 902)) AS line \gset
SELECT atk.refused(atk.staff(902, 5001), format('SELECT public.cancel_order_line(%s, false)', :child), 'SPLIT_CHILD', 'H09 cancel one piece of a split sale directly');
SELECT pg_temp.left_of(5000) AS before_cancel \gset
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.cancel_order_line(%s, false)', :line), 'H09 allowed: cancel a line (back to stock)');
SELECT atk.refused(atk.staff(902, 5001), format('SELECT public.cancel_order_line(%s, true)', :line), 'LINE_ALREADY_CANCELLED', 'H09 cancel it again, as wasted');
SELECT ok(pg_temp.left_of(5000) + pg_temp.left_of(5001) > :before_cancel, 'H09 the stock came back');
SELECT ok(pg_temp.stock_ok(), 'H09 every product''s stock still = the sum of its batches');
SELECT is((SELECT count(*) FROM public.product_finish WHERE id_business BETWEEN 901 AND 904 AND (item_left < 0 OR item_left > quantity)), 0::bigint,
  'H every batch holds between 0 and what it received');

-- M03: after everything above, every stored total still equals its true count (the nightly check finds nothing)
SELECT is(atk.drift(), '', 'M03 no cache differs from its rows after this file''s actions');

SELECT * FROM finish();
ROLLBACK;

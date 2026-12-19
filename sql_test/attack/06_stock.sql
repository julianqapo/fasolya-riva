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
SELECT atk.refused(atk.staff(902, 5001), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":9}]'')', 'INSUFFICIENT_STOCK', 'H02 sell 9 when 8 are left');
SELECT atk.allowed(atk.staff(902, 5001), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":2}]'')', 'H02 allowed: sell 2');
SELECT is(pg_temp.left_of(5001) || '/' || pg_temp.left_of(5000), '0.000/6.000', 'H02 the 2 came 1 from the expiring batch, 1 from the other');
SELECT ok(pg_temp.stock_ok(), 'H02 every product''s stock = the sum of its batches');

-- H03: a loss bigger than the batch holds
SELECT atk.refused(atk.owner(902), f, 'INSUFFICIENT_STOCK', 'H03 ' || split_part(f, '(', 1) || ' 7 from a batch of 6') FROM unnest(ARRAY[
  'SELECT public.record_damage(gen_random_uuid(), 5000, 7)', 'SELECT public.record_write_off(gen_random_uuid(), 5000, 7)',
  'SELECT public.record_consumption(gen_random_uuid(), 5000, 7)', 'SELECT public.record_return_to_supplier(gen_random_uuid(), 5000, 7)']) f;
SELECT atk.refused(atk.owner(902), 'SELECT public.record_damage(gen_random_uuid(), 5001, 1)', 'INSUFFICIENT_STOCK', 'H03 damage 1 from an empty batch');

-- H04: stock comes in only on a supplier's invoice (STOCK FROM AN INVOICE RULE, 0371): never "made here", and since 0372
-- there is no "made here" to ask for (product_finish.source and receive_stock.p_source are gone)
SELECT atk.refused(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 600, NULL)$$, 'BATCH_NEEDS_INVOICE',
  'H04 a batch with no invoice, by the owner');
SELECT atk.refused(atk.staff(902, 5003), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 600)$$, 'BATCH_NEEDS_INVOICE',
  'H04 a batch with its invoice left out, by staff who receive stock');
SELECT ok(atk.run(atk.owner(902), $$SELECT public.receive_stock(p_request_key => gen_random_uuid(), p_id_product => 5000, p_quantity => 4,
  p_total_cost => 600, p_source => 'production', p_id_invoice => NULL)$$) <> 'ok', 'H04 p_source is gone: "made here" cannot be asked for');
SELECT hasnt_column('public', 'product_finish', 'source', 'H04 product_finish has no source: whether a batch was bought is its invoice');
SELECT hasnt_type('public', 'batch_source', 'H04 the batch_source type is gone');
SELECT (atk.val(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 600, 5000)$$) ->> 'id_product_finish') AS new_batch \gset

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
SELECT atk.allowed(atk.owner(902), $$SELECT public.correct_batch(5001, 3, 2700, 'supplier charged 2,700')$$, 'H06 allowed: same quantity, new total (900 each)');

-- H10: a cost correction changes the profit of old lines, never what the customer paid
SELECT is((SELECT count(*) FROM public.reservation_order o WHERE o.id_business = 902 AND o.id_product_finish = 5001 AND o.price_buy <> 900), 0::bigint,
  'H10 the lines from batch 5001 now cost 900');
SELECT is((SELECT count(*) FROM public.reservation_order o WHERE o.id_business = 902 AND o.id_product_finish = 5001 AND o.price_sell <> 1500), 0::bigint,
  'H10 their price stays 1,500');

-- H07: a batch something left cannot be deleted
SELECT atk.refused(atk.owner(902), 'SELECT public.delete_unused_batch(5000)', 'BATCH_HAS_MOVEMENTS', 'H07 delete a batch with movements');
SELECT atk.allowed(atk.owner(902), format('SELECT public.delete_unused_batch(%s)', :new_batch), 'H07 allowed: delete the untouched batch');

-- H08: receiving stock on a dish, or at a negative cost
SELECT atk.refused(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5001, 1, 100, 5000)$$, 'PRODUCT_IS_PREPARED', 'H08 stock for a dish');
SELECT ok(atk.run(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, -1, 5000)$$) <> 'ok', 'H08 a negative cost');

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

-- H11 (BATCH TOTAL RULE, 0087): a batch is saved at what the supplier charged for it, so the invoice matches the paper.
-- Each "fails before 0087" test below failed on the old code, which took the cost of one.
SELECT atk.val(atk.owner(902), 'SELECT public.record_add_take_money(gen_random_uuid(), 50000, 5000)');
SELECT (atk.val(atk.owner(902), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)') ->> 'id_invoice')::bigint AS h11inv \gset
SELECT (atk.val(atk.owner(902), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 10000, %s)$$, :h11inv))
        ->> 'id_product_finish')::bigint AS h11b \gset
SELECT is((SELECT trim_scale(total) || '/' || trim_scale(final_total) FROM public.invoice WHERE id_business = 902 AND id = :h11inv), '10000/10000',
  'H11 "3 cartons for 10,000": the invoice is 10,000, as on the paper (fails before 0087)');
SELECT is((SELECT trim_scale(total_cost) || '/' || trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 902 AND id = :h11b),
  '10000/3333.333333/3333.333333', 'H11 the batch keeps the total; one carton costs 3,333.333333 (6 digits after the point, 0349)');
SELECT atk.allowed(atk.owner(902), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 10000, 5000, 'cash')$$, :h11inv),
  'H11 allowed: paying the supplier the 10,000 on the paper');
SELECT is((SELECT is_paid FROM public.invoice WHERE id_business = 902 AND id = :h11inv), true, 'H11 the invoice is paid, nothing left owed');
SELECT atk.refused(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, -1, 5000)$$, 'NEGATIVE_VALUE', 'H11 a negative total');
SELECT atk.refused(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, NULL, 5000)$$, 'NEGATIVE_VALUE', 'H11 no total');
SELECT atk.refused(atk.owner(902), format('SELECT public.correct_batch(%s, 3, -1, %L)', :h11b, 'x'), 'NEGATIVE_VALUE', 'H11 a correction to a negative total');
SELECT atk.refused(atk.owner(901), format('SELECT public.correct_batch(%s, 3, 9000, %L)', :h11b, 'x'), 'NOT_FOUND', 'H11 another business corrects the batch');
-- a return takes its share of the total off: 1 of 3 → 3,333.333; the last 2 → 6,666.667, so all 3 come off as exactly 10,000.
-- The invoice is paid, so the supplier's refund comes first (INVOICE PAID ABOVE TOTAL RULE, 0254)
SELECT atk.refused(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :h11b), 'OVERPAY',
  'H11 a carton back before the supplier''s refund (0254)');
SELECT atk.allowed(atk.owner(902), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 10000, 5000, 'cash')$$, :h11inv),
  'H11 allowed: the supplier gives the 10,000 back');
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :h11b), 'H11 allowed: 1 carton back to the supplier');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h11inv), 6666.667, 'H11 the return took its share, 3,333.333, off the invoice');
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 2)', :h11b), 'H11 allowed: the last 2 back');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h11inv), 0::numeric, 'H11 everything returned: the invoice is 0, never below');
-- a dollar invoice: 3 for $10 at 1,310 is 13,100 IQD; one is 4,366.666667 IQD, rounded once from the exact total (not $3.333 × 1,310 = 4,366.23)
SELECT (atk.val(atk.owner(902), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5001)') ->> 'id_invoice')::bigint AS h11usd \gset
SELECT (atk.val(atk.owner(902), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 10, %s)$$, :h11usd))
        ->> 'id_product_finish')::bigint AS h11ub \gset
SELECT is((SELECT trim_scale(total) || '/' || trim_scale(final_total_base) FROM public.invoice WHERE id_business = 902 AND id = :h11usd), '10/13100', 'H11 the dollar invoice is $10 = 13,100 IQD');
SELECT is((SELECT trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 902 AND id = :h11ub), '3.333333/4366.666667', 'H11 one costs $3.333333, 4,366.666667 IQD');
-- a correction: the supplier really charged $9 for 3 → the invoice and the cost of one follow
SELECT atk.allowed(atk.owner(902), format('SELECT public.correct_batch(%s, 3, 9, %L)', :h11ub, 'supplier charged $9'), 'H11 allowed: correct the total');
SELECT is((SELECT trim_scale(total) FROM public.invoice WHERE id_business = 902 AND id = :h11usd) || '/' ||
          (SELECT trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 902 AND id = :h11ub), '9/3/3930',
  'H11 the invoice is $9 and one costs $3, 3,930 IQD');
-- the table itself (as the database owner, past the functions): a negative total refused; a cost of one typed by hand is put back
SET LOCAL app.correct_batch = 'on';
UPDATE public.product_finish SET cost = 1, cost_base = 1 WHERE id_business = 902 AND id = :h11ub;
SELECT is((SELECT trim_scale(cost) || '/' || trim_scale(cost_base) FROM public.product_finish WHERE id_business = 902 AND id = :h11ub), '3/3930',
  'H11 a cost of one written straight into the table is put back from the total');
SET LOCAL app.correct_batch = 'off';
SELECT throws_ok($$INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, total_cost, cost, cost_base, item_left)
                   VALUES (902, 5000, 5000, 2, -5, 0, 0, 0)$$, '23514', NULL, 'H11 a negative total written straight into the table');
SELECT is(atk.run(atk.owner(902), format('UPDATE public.product_finish SET total_cost = 1 WHERE id_business = 902 AND id = %s', :h11ub)), '42501',
  'H11 a login cannot change a batch''s total itself');

-- H12 (0090): returns split into several movements take off the same as one return, and never past the paper.
-- Fails before 0090: each movement was rounded alone, so 3 returns of 1 from a batch of 3 bought for 10 left the
-- invoice at 1 (3 × ROUND(10/3) = 9). Undoing one then left 4; the net of 2 must leave 10 − 7 = 3.
SELECT (atk.val(atk.owner(902), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)') ->> 'id_invoice')::bigint AS h12inv \gset
SELECT (atk.val(atk.owner(902), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 10, %s)$$, :h12inv))
        ->> 'id_product_finish')::bigint AS h12b \gset
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :h12b), 'H12 allowed: the first unit back');
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :h12b), 'H12 allowed: the second unit back');
SELECT (atk.val(atk.owner(902), format('SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)', :h12b)) ->> 'id')::bigint AS h12m \gset
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h12inv), 0::numeric,
  'H12 three returns of 1 take the whole 10 off (fails before 0090: left 1)');
SELECT atk.allowed(atk.owner(902), format('SELECT public.cancel_movement(%s)', :h12m), 'H12 allowed: undo one return');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h12inv), 3.333,
  'H12 two units still returned: the invoice is 10 − ROUND(20/3, 3) = 3.333 (fails before 0090: each return rounded alone)');
SELECT atk.allowed(atk.owner(902), format('SELECT public.correct_batch(%s, 3, 20, %L)', :h12b, 'the paper says 20'), 'H12 allowed: correct the total');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h12inv), 6.667,
  'H12 after the correction, 2 of 3 returned leaves 20 − ROUND(40/3, 3) = 6.667');

-- H13 (0091): a wasted cancel's damage can be undone. The line stays cancelled. A sale still cannot.
-- Fails before 0091: cancel_movement raised MOVEMENT_LINKED, and the can stayed out of stock.
SELECT (SELECT COALESCE(sum(item_left), 0) FROM public.product_finish WHERE id_business = 902 AND id_product = 5000) AS h13before \gset
SELECT (atk.val(atk.staff(902, 5001), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')') -> 'id_reservation_order' ->> 0)::bigint AS h13line \gset
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.cancel_order_line(%s, true)', :h13line), 'H13 allowed: cancel the cola as wasted');
SELECT is((SELECT COALESCE(sum(item_left), 0) FROM public.product_finish WHERE id_business = 902 AND id_product = 5000),
  (:h13before)::numeric - 1, 'H13 wasted: the can left the stock');
SELECT id AS h13dmg FROM public.product_finish_movement
 WHERE id_business = 902 AND id_reservation_order = :h13line AND type = 'damaged' AND quantity > 0 \gset
SELECT atk.allowed(atk.owner(902), format('SELECT public.cancel_movement(%s, %L)', :h13dmg, 'it was not opened'),
  'H13 allowed: undo the wasted damage (fails before 0091: MOVEMENT_LINKED)');
SELECT is((SELECT COALESCE(sum(item_left), 0) FROM public.product_finish WHERE id_business = 902 AND id_product = 5000),
  (:h13before)::numeric, 'H13 the can is back in stock');
SELECT is((SELECT is_deleted AND is_wasted FROM public.reservation_order WHERE id_business = 902 AND id = :h13line), true,
  'H13 the line stays cancelled and marked wasted');
SELECT ok(atk.run(atk.owner(902), format('SELECT public.cancel_movement(%s, %L)',
  (SELECT min(id) FROM public.product_finish_movement WHERE id_business = 902 AND id_reservation_order = :h13line AND type = 'sold' AND quantity > 0),
  'put the sale back')) <> 'ok', 'H13 a sale is still not undone from the stock screen');

-- H14 (0363): delete checks first. A used batch is refused with BATCH_HAS_MOVEMENTS and stays, with its
-- stock and invoice unchanged; a batch nothing was taken from deletes, and its stock and invoice go back.
SELECT (atk.val(atk.owner(902), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS h14inv \gset
SELECT (atk.val(atk.owner(902), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 2, 1000, %s)$$, :h14inv))
        ->> 'id_product_finish')::bigint AS h14used \gset
SELECT atk.allowed(atk.owner(902), format($$SELECT public.record_damage(gen_random_uuid(), %s, 1)$$, :h14used),
  'H14 allowed: damage 1 from the new batch, so it is used');
SELECT atk.refused(atk.owner(902), format($$SELECT public.delete_unused_batch(%s)$$, :h14used), 'BATCH_HAS_MOVEMENTS',
  'H14 delete a used batch is refused with its code');
SELECT is(pg_temp.left_of(:h14used), 1.000, 'H14 the used batch stays, with 1 left');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h14inv), 1000::numeric,
  'H14 its invoice is unchanged');
SELECT (atk.val(atk.owner(902), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 1500, %s)$$, :h14inv))
        ->> 'id_product_finish')::bigint AS h14free \gset
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h14inv), 2500::numeric,
  'H14 the second batch took the invoice to 2,500');
SELECT atk.allowed(atk.owner(902), format($$SELECT public.delete_unused_batch(%s)$$, :h14free),
  'H14 allowed: delete a batch nothing was taken from');
SELECT is((SELECT count(*) FROM public.product_finish WHERE id_business = 902 AND id = :h14free), 0::bigint,
  'H14 that batch is gone');
SELECT is((SELECT total FROM public.invoice WHERE id_business = 902 AND id = :h14inv), 1000::numeric,
  'H14 its 1,500 came off the invoice');

-- H15 (0372): a batch made here before 0371 has no invoice (id_invoice NULL): it costs in base, it is still sold and marked
-- out, and it still cannot go back to a supplier. Made as a shop PC made one then: the guard that refuses it now is off for
-- this one row.
ALTER TABLE public.product_finish DISABLE TRIGGER trg_product_finish_not_prepared;
INSERT INTO public.product_finish (id, id_business, id_product, quantity, item_left, total_cost, cost, cost_base) VALUES (7100, 901, 5000, 5, 0, 500, 0, 0);
ALTER TABLE public.product_finish ENABLE TRIGGER trg_product_finish_not_prepared;
SELECT is((SELECT row(id_invoice, item_left, cost_base)::text FROM public.product_finish WHERE id_business = 901 AND id = 7100), '(,5.000,100.000000)',
  'H15 a batch with no invoice: all 5 left, 100 each in the base currency');
SELECT atk.refused(atk.owner(901), 'SELECT public.record_return_to_supplier(gen_random_uuid(), 7100, 1)', 'INVALID_VALUE',
  'H15 a batch with no invoice cannot go back to a supplier');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_damage(gen_random_uuid(), 7100, 1)', 'H15 allowed: it is still marked out');

-- M03: after everything above, every stored total still equals its true count (the nightly check finds nothing)
SELECT is(atk.drift(), '', 'M03 no cache differs from its rows after this file''s actions');

SELECT * FROM finish();
ROLLBACK;

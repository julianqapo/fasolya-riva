-- sql_test/attack/150_correct_batch_expiry.sql — BATCH CORRECTION RULE + expiry date range (0446):
--   1. correct_batch fixes a mistyped or missing expiry_date on a batch even after sales/movements and even on a
--      paid invoice (without triggering OVERPAY), immediately updating list_stock.expired_left and FEFO order.
--   2. Legacy 4-arg calls (p_set_expiry defaulted to false) keep the existing expiry_date untouched (Going back);
--      passing NULL with p_set_expiry => true clears expiry_date.
--   3. product_finish.expiry_date is restricted to 2000-01-01..2199-12-31 by fn_product_finish_expiry_range
--      (DATABASE IS THE GATE RULE, skipping sync pushes and unchanged expiry_date so legacy rows still sell and
--      older shop PCs never jam sync_queue) and checked with EXPIRY_INVALID in correct_batch, receive_stock and fn_receive_lines.
--   4. trg_product_finish_supplier_removed_update blocks expiry-only edits on a removed supplier's invoice with
--      SUPPLIER_REMOVED (REMOVED SUPPLIER RULE).
--   5. Permissions (receive_stock) and cross-business isolation (NOT_FOUND, identical message) still apply.
-- Fails before 0446: correct_batch had no expiry inputs (so a mistyped expiry after 1 unit moved was permanent),
-- receive_stock / fn_receive_lines / product_finish accepted years like 0202 or 9999, and expiry-only updates
-- bypassed trg_product_finish_supplier_removed_update.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;

CREATE FUNCTION pg_temp.stock_row(p_search text) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT atk.val(atk.owner(901), format($$SELECT public.list_stock('all', %L, 'name', false, 'en', 0)$$, p_search)) -> 'rows' -> 0 $f$;

SELECT public.fn_business_today(901) AS today \gset
SELECT atk.bought(atk.owner(901), 5000, '{"en":"Fresh Milk","ar":"-","syr":"-","ku":"-"}', 'piece') AS milk \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_price(%s, 2000)', :milk), 'EB01 setup: Milk price set');

-- Open a dedicated invoice, receive 10 Milk with a mistyped expired date (yesterday), pay the invoice in full, sell 2
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS inv_paid \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 10, 10000, %s, %L)$$,
  :milk, :inv_paid, (:'today'::date - 1))) ->> 'id_product_finish')::bigint AS b1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 10000, 5000, 'card')$$, :inv_paid),
  'EB01 setup: invoice paid in full');
SELECT is((SELECT is_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_paid), true, 'EB01 setup: invoice is_paid');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":2}]')$$, :milk),
  'EB01 setup: 2 units sold from batch');
SELECT atk.refused(atk.owner(901), format('SELECT public.delete_unused_batch(%s)', :b1), 'BATCH_HAS_MOVEMENTS',
  'EB01 setup: batch cannot be deleted after a sale');
SELECT is((pg_temp.stock_row('Fresh Milk') ->> 'expired_left')::numeric, 8.000, 'EB01 before fix: 8 remaining units flagged expired');

-- ── EB01: Fix mistyped expiry after sales on a fully paid invoice (no OVERPAY, expired_left clears, audit logged) ───
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'fixed mistyped year', %L, true)$$,
  :b1, (:'today'::date + 30)), 'EB01 allowed: fix expiry after sales on paid invoice');
SELECT is((SELECT expiry_date FROM public.product_finish WHERE id_business = 901 AND id = :b1),
  (:'today'::date + 30), 'EB01 expiry_date updated');
SELECT is((SELECT item_left FROM public.product_finish WHERE id_business = 901 AND id = :b1),
  8.000, 'EB01 item_left unchanged');
SELECT is((SELECT is_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_paid),
  true, 'EB01 paid invoice stays paid');
SELECT is((pg_temp.stock_row('Fresh Milk') ->> 'expired_left')::numeric, 0::numeric, 'EB01 after fix: 0 units expired');
SELECT is((SELECT details -> 'expiry_date' ->> 'old_value' || '->' || (details -> 'expiry_date' ->> 'new_value')
             FROM public.log WHERE id_business = 901 AND table_name = 'product_finish' AND record_id = :b1
             ORDER BY id DESC LIMIT 1),
  (:'today'::date - 1)::text || '->' || (:'today'::date + 30)::text, 'EB01 audit log records old and new expiry_date');

-- ── EB02: Legacy 4-arg call keeps expiry untouched; explicit NULL with p_set_expiry => true clears it ──────────────
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'legacy 4-arg call')$$, :b1),
  'EB02 allowed: legacy 4-arg call');
SELECT is((SELECT expiry_date FROM public.product_finish WHERE id_business = 901 AND id = :b1),
  (:'today'::date + 30), 'EB02 legacy 4-arg call preserves existing expiry_date');
SELECT is((SELECT details ? 'expiry_date' FROM public.log WHERE id_business = 901 AND table_name = 'product_finish' AND record_id = :b1
             ORDER BY id DESC LIMIT 1),
  false, 'EB02 audit log omits expiry_date when unchanged');

SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'no expiry on box', NULL, true)$$, :b1),
  'EB02 allowed: clear expiry_date to NULL');
SELECT is((SELECT expiry_date FROM public.product_finish WHERE id_business = 901 AND id = :b1),
  NULL, 'EB02 expiry_date cleared to NULL');
SELECT is((SELECT (details -> 'expiry_date' ->> 'old_value') || '->' || COALESCE(details -> 'expiry_date' ->> 'new_value', 'NULL')
             FROM public.log WHERE id_business = 901 AND table_name = 'product_finish' AND record_id = :b1
             ORDER BY id DESC LIMIT 1),
  (:'today'::date + 30)::text || '->NULL', 'EB02 audit log records clearing expiry_date to NULL');

-- ── EB03: Corrected expiry immediately drives FEFO picking on the next sale ─────────────────────────────────────────
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 5, 5000, 5000, %L)$$,
  :milk, (:'today'::date + 60))) ->> 'id_product_finish')::bigint AS b2 \gset
-- Set b1 to expire sooner than b2 (+10 vs +60): sale must take from b1
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'sooner', %L, true)$$,
  :b1, (:'today'::date + 10)), 'EB03 setup: b1 expires sooner than b2');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":1}]')$$, :milk),
  'EB03 sale 1');
SELECT is((SELECT array[item_left] FROM public.product_finish WHERE id_business = 901 AND id = :b1)
       || (SELECT array[item_left] FROM public.product_finish WHERE id_business = 901 AND id = :b2),
  array[7, 5]::numeric[], 'EB03 sale 1 took from b1 (soonest expiry)');
-- Move b1 later than b2 (+90 vs +60): next sale must take from b2
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'later', %L, true)$$,
  :b1, (:'today'::date + 90)), 'EB03 setup: b1 moved later than b2');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":1}]')$$, :milk),
  'EB03 sale 2');
SELECT is((SELECT array[item_left] FROM public.product_finish WHERE id_business = 901 AND id = :b1)
       || (SELECT array[item_left] FROM public.product_finish WHERE id_business = 901 AND id = :b2),
  array[7, 4]::numeric[], 'EB03 sale 2 took from b2 (now soonest expiry)');

-- ── EB04: 2000–2199 range enforced in RPCs (EXPIRY_INVALID) and table constraint (DATABASE IS THE GATE RULE) ────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'bad', %L::date, true)$$, :b1, d),
  'EXPIRY_INVALID', 'EB04 correct_batch refuses ' || d)
  FROM unnest(ARRAY['1999-12-31', '0202-12-01', '2200-01-01', 'infinity', '-infinity']) d;
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'min bound', DATE '2000-01-01', true)$$, :b1),
  'EB04 correct_batch accepts 2000-01-01');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 10, 10000, 'max bound', DATE '2199-12-31', true)$$, :b1),
  'EB04 correct_batch accepts 2199-12-31');

SELECT atk.refused(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 1, 100, 5000, %L::date)$$, :milk, d),
  'EXPIRY_INVALID', 'EB04 receive_stock refuses ' || d)
  FROM unnest(ARRAY['1999-12-31', '0202-12-01', '2200-01-01', 'infinity', '-infinity']) d;

SELECT atk.refused(atk.owner(901), format($$SELECT public.receive_stock_lines(gen_random_uuid(), 5000, %L)$$,
  format('[{"id_product": %s, "quantity": 1, "total": 100, "expiry": %s}]', :milk, to_json(d))),
  'EXPIRY_INVALID', 'EB04 receive_stock_lines refuses ' || d)
  FROM unnest(ARRAY['1999-12-31', '0202-12-01', '2200-01-01']) d;
SELECT atk.refused(atk.owner(901), format($$SELECT public.create_invoice_with_stock(gen_random_uuid(), 5000, 5000, NULL, %L)$$,
  format('[{"id_product": %s, "quantity": 1, "total": 100, "expiry": "0202-12-01"}]', :milk)),
  'EXPIRY_INVALID', 'EB04 create_invoice_with_stock refuses 0202-12-01');
-- Format errors still raise INVALID_VALUE (as 104_invoice_lines_and_barcode IL03 expects)
SELECT atk.refused(atk.owner(901), format($$SELECT public.receive_stock_lines(gen_random_uuid(), 5000, %L)$$,
  format('[{"id_product": %s, "quantity": 1, "total": 100, "expiry": "2027-02-30"}]', :milk)),
  'INVALID_VALUE', 'EB04 receive_stock_lines still refuses impossible calendar day with INVALID_VALUE');

-- Table guard trigger backstop: direct INSERT / UPDATE bypassing RPCs is refused with EXPIRY_INVALID
SELECT is(pg_temp.direct(format($$INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (901, %s, 5000, 1, 1, 100, 100, 100, DATE '1999-12-31')$$, :milk)),
  'EXPIRY_INVALID', 'EB04 direct INSERT with 1999-12-31 refused by fn_product_finish_expiry_range');
SELECT is(pg_temp.direct(format($$UPDATE public.product_finish SET expiry_date = DATE '2200-01-01' WHERE id_business = 901 AND id = %s$$, :b1)),
  'EXPIRY_INVALID', 'EB04 direct UPDATE with 2200-01-01 refused by fn_product_finish_expiry_range');

-- SAFE CONSTRAINT RULE: a legacy batch saved before 0446 with a mistyped year (simulated via sync push bypass)
-- must still allow sales, stock-outs, legacy 4-arg corrections, and fixing via correct_batch
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 3, 3000, 5000, DATE '2027-12-01')$$, :milk))
  ->> 'id_product_finish')::bigint AS b_legacy \gset
SELECT set_config('app.sync_push', 'on', true);
SET LOCAL ROLE fasolya_sync_apply;
UPDATE public.product_finish SET expiry_date = DATE '0202-12-01' WHERE id_business = 901 AND id = :b_legacy;
RESET ROLE;
SELECT set_config('app.sync_push', '', true);
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_write_off(gen_random_uuid(), %s, 1, 'legacy batch still works')$$, :b_legacy),
  'EB04b legacy out-of-range batch still allows stock-out without breaking checkout/write-off');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 3, 3000, 'legacy 4-arg call')$$, :b_legacy),
  'EB04b legacy 4-arg correction on out-of-range batch keeps working');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_batch(%s, 3, 3000, 'fix legacy year', DATE '2027-12-01', true)$$, :b_legacy),
  'EB04b legacy out-of-range batch can be fixed via correct_batch');
SELECT is((SELECT expiry_date FROM public.product_finish WHERE id_business = 901 AND id = :b_legacy),
  DATE '2027-12-01', 'EB04b legacy batch expiry_date fixed');

-- ── EB05: Removed supplier guard blocks expiry-only edits (REMOVED SUPPLIER RULE) ───────────────────────────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.create_supplier(gen_random_uuid(), 'Old Dairy', NULL)$$) ->> 'id')::bigint AS old_sup \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :old_sup)) ->> 'id_invoice')::bigint AS old_inv \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 2, 2000, %s, %L)$$,
  :milk, :old_inv, (:'today'::date + 20))) ->> 'id_product_finish')::bigint AS old_b \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 2000, 5000, 'card')$$, :old_inv),
  'EB05 setup: old supplier invoice paid');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_supplier(%s, 'Old Dairy', NULL, false, true)$$, :old_sup),
  'EB05 setup: old supplier removed');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_batch(%s, 2, 2000, 'expiry only', %L, true)$$,
  :old_b, (:'today'::date + 40)), 'SUPPLIER_REMOVED', 'EB05 correct_batch expiry-only edit on removed supplier refused');
SELECT is(pg_temp.direct(format($$UPDATE public.product_finish SET expiry_date = %L WHERE id_business = 901 AND id = %s$$,
  (:'today'::date + 40), :old_b)), 'SUPPLIER_REMOVED', 'EB05 direct expiry_date UPDATE on removed supplier refused');

-- ── EB06: Permissions and cross-business isolation ──────────────────────────────────────────────────────────────────
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.correct_batch(%s, 10, 10000, 'waiter', %L, true)$$,
  :b1, (:'today'::date + 15)), 'NO_PERMISSION', 'EB06 waiter without receive_stock refused');
SELECT atk.refused(atk.staff(901, 5004), format($$SELECT public.correct_batch(%s, 10, 10000, 'suspended', %L, true)$$,
  :b1, (:'today'::date + 15)), 'STAFF_INACTIVE', 'EB06 suspended staff refused');
SELECT atk.refused(atk.owner(902), format($$SELECT public.correct_batch(%s, 10, 10000, 'other biz', DATE '1999-01-01', true)$$, :b1),
  'NOT_FOUND', 'EB06 another business gets NOT_FOUND before date check');
SELECT is(atk.drift(), '', 'EB07 no cache drift after all expiry corrections');

SELECT * FROM finish();
ROLLBACK;

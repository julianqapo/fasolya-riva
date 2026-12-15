-- sql_test/attack/74_invoice_paid_above_total.sql — INVOICE PAID ABOVE TOTAL RULE (0254, trg_invoice_paid_above_total): a
-- supplier invoice's total may never go down below what was already paid on it, whatever lowers it: deleting a batch,
-- returning goods, correcting a batch, a discount, or a row written straight into the table. Staff record the supplier's
-- refund first. Let through: only the nightly recount.
-- Fails before 0254: IV01 and IV02 were saved (delete_unused_batch and record_return_to_supplier checked nothing), and so
-- were the direct writes of IV05.
-- Restaurant 901: supplier 5000 'Al-Noor', cola (product 5000), IQD (currency 5000); staff 5003 has every permission.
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

-- ── Abu Ali's invoice: 10 crates for 100,000, paid in full by card ──
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS inv \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100000, 'purchase', %s)$$, :inv))
  ->> 'id_product_finish')::bigint AS batch \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 100000, 5000, 'card')$$, :inv),
  'IV00 setup: the invoice is paid in full');

-- IV01-IV04 refused, nothing saved: every function that lowers a paid invoice's total
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.delete_unused_batch(%s)$$, :batch),
  'OVERPAY', 'IV01 delete the unused batch of a paid invoice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 5)$$, :batch),
  'OVERPAY', 'IV02 return 5 of the 10 paid crates before the supplier''s refund');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.correct_batch(%s, 10, 50000, 'typed wrong')$$, :batch),
  'OVERPAY', 'IV03 correct the batch down to 50,000');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_discount(NULL, %s, 'amount', 1)$$, :inv),
  'OVERPAY', 'IV04 a discount of 1 on a paid invoice');

-- IV05 refused: the same written straight into the tables
SELECT is(pg_temp.direct(format('DELETE FROM public.product_finish WHERE id_business = 901 AND id = %s', :batch)),
  'OVERPAY', 'IV05 the batch deleted straight from its table');
SELECT is(pg_temp.direct(format($$INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff)
    VALUES (901, %s, 'returned_to_supplier', 5, 5003)$$, :batch)),
  'OVERPAY', 'IV05 a return written straight into the movements');
SELECT is(pg_temp.direct(format('UPDATE public.invoice SET total = 50000 WHERE id_business = 901 AND id = %s', :inv)),
  'OVERPAY', 'IV05 the invoice total lowered straight in its table');

-- IV06 the nightly recount writes the true values whatever they are
SELECT set_config('app.reconcile', 'on', true);
SELECT is(pg_temp.direct(format('UPDATE public.invoice SET total = 50000 WHERE id_business = 901 AND id = %s', :inv)),
  'saved', 'IV06 allowed: the nightly recount (app.reconcile)');
SELECT set_config('app.reconcile', '', true);

-- IV07 allowed: the supplier's refund first, then the return; then the rest refunded and the batch deleted
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 50000, 5000, 'card')$$, :inv),
  'IV07 Abu Ali gives back 50,000');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 5)$$, :batch),
  'IV07 allowed: then the 5 crates go back');
SELECT is((SELECT ARRAY[final_total, amount_paid] FROM public.invoice WHERE id_business = 901 AND id = :inv), ARRAY[50000, 50000]::numeric[],
  'IV07 the invoice is 50,000, paid 50,000');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_return_to_supplier(gen_random_uuid(), %s, 1)$$, :batch),
  'OVERPAY', 'IV07 one more crate back before its refund');

-- IV08 paid before any goods arrived (PAYING A SUPPLIER IN ADVANCE): the goods may come to less than was paid, but once
-- they are on it, its total never goes further down until the supplier's refund, not even by deleting its only batch
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS adv \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 20000, 5000, 'card')$$, :adv),
  'IV08 20,000 paid before the goods');
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 4, 10000, 'purchase', %s)$$, :adv))
  ->> 'id_product_finish')::bigint AS advbatch \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.correct_batch(%s, 4, 8000, 'typed wrong')$$, :advbatch),
  'OVERPAY', 'IV08 with goods on it, its total still never goes further below what was paid');
SELECT is((SELECT ARRAY[final_total, amount_paid] FROM public.invoice WHERE id_business = 901 AND id = :adv), ARRAY[10000, 20000]::numeric[],
  'IV08 allowed: goods of 10,000 on 20,000 paid in advance (the supplier owes 10,000 back)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.delete_unused_batch(%s)$$, :advbatch),
  'OVERPAY', 'IV08 its only batch deleted while 20,000 is paid on it');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 20000, 5000, 'card')$$, :adv),
  'IV08 the supplier gives back the 20,000');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.delete_unused_batch(%s)$$, :advbatch),
  'IV08 allowed: then the batch is deleted');

-- IV09 allowed: an unpaid invoice's batch is deleted as before
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS unpaid \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 2, 3000, 'purchase', %s)$$, :unpaid))
  ->> 'id_product_finish')::bigint AS ubatch \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.delete_unused_batch(%s)$$, :ubatch), 'IV09 allowed: nothing was paid on it');

-- IV10 (0341) paid in advance above its goods: a fix that raises the total is saved; one that lowers it is still refused.
-- Fails before 0341: correct_batch and set_discount refused any change while the invoice was paid above its total.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$) ->> 'id_invoice')::bigint AS ahead \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 500000, 5000, 'card')$$, :ahead),
  'IV10 500,000 paid to Abu Ali before the goods');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_discount(NULL, %s, 'percent', 10)$$, :ahead),
  'IV10 a 10% discount agreed before the goods');
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 100, 400000, 'purchase', %s)$$, :ahead))
  ->> 'id_product_finish')::bigint AS aheadbatch \gset
SELECT is((SELECT ARRAY[final_total, amount_paid] FROM public.invoice WHERE id_business = 901 AND id = :ahead), ARRAY[360000, 500000]::numeric[],
  'IV10 100 crates of 400,000 less 10%: 360,000 on 500,000 paid');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.correct_batch(%s, 110, 440000, 'it was 110 crates')$$, :aheadbatch),
  'IV10 allowed: the batch fixed up to 110 crates (440,000)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_discount(NULL, %s, 'percent', 5)$$, :ahead),
  'IV10 allowed: the discount fixed down to 5%');
SELECT is((SELECT ARRAY[final_total, amount_paid] FROM public.invoice WHERE id_business = 901 AND id = :ahead), ARRAY[418000, 500000]::numeric[],
  'IV10 the invoice is 418,000 on 500,000 paid (the supplier owes 82,000 back)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.correct_batch(%s, 100, 400000, 'typed wrong')$$, :aheadbatch),
  'OVERPAY', 'IV10 the batch fixed down: its total goes further below what was paid');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_discount(NULL, %s, 'percent', 20)$$, :ahead),
  'OVERPAY', 'IV10 a bigger discount: its total goes further below what was paid');

SELECT is(atk.drift(), '', 'IV00-IV10 every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

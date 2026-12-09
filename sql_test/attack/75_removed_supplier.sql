-- sql_test/attack/75_removed_supplier.sql — REMOVED SUPPLIER RULE (0259): a supplier is removed only once no money is open
-- with them, in any currency (SUPPLIER_OWED, SUPPLIER_OWES_US), by update_supplier and by the supplier table itself; and a
-- removed supplier's invoices never change again, nor is one opened for them (SUPPLIER_REMOVED, the invoice table). Only
-- the nightly recount is let through.
-- Fails before 0259: RS01-RS03 were saved (Fresh Farms removed while 100,000 was owed, hidden from every screen), and so
-- were RS05 and RS06 (a refund on a removed supplier's paid invoice made money owed again, out of sight).
-- Restaurant 901: cola (product 5000), IQD (currency 5000); staff 5003 has every permission, 5001 'waiter' none of these.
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
CREATE FUNCTION pg_temp.remove(p_id bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT format($$SELECT public.update_supplier(%s, 'Fresh Farms', NULL, true, true)$$, p_id) $f$;

-- ── Fresh Farms: 10 crates for 100,000, nothing paid yet ──
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Fresh Farms', NULL)$$) ->> 'id')::bigint AS fresh \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :fresh)) ->> 'id_invoice')::bigint AS inv \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100000, 'purchase', %s)$$, :inv))
  ->> 'id_product_finish')::bigint AS batch \gset

-- RS01 refused, nothing saved: removed while the business still owes them
SELECT atk.refused(atk.staff(901, 5003), pg_temp.remove(:fresh), 'SUPPLIER_OWED', 'RS01 Fresh Farms removed while 100,000 is owed');
-- RS02 a login without receive_stock is refused before anything is read
SELECT atk.refused(atk.staff(901, 5001), pg_temp.remove(:fresh), 'NO_PERMISSION', 'RS02 a waiter removes Fresh Farms');
-- RS03 the same removal written straight into the table, past the function
SELECT is(pg_temp.direct(format('UPDATE public.supplier SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = %s', :fresh)),
  'SUPPLIER_OWED', 'RS03 the removal written straight into the supplier table');

-- RS04 refused while they owe the business: paid 120,000 on goods of 100,000 (paid in advance, then the goods came less)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 100000, 5000, 'card')$$, :inv),
  'RS04 setup: the 100,000 paid');
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :fresh)) ->> 'id_invoice')::bigint AS adv \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 20000, 5000, 'card')$$, :adv),
  'RS04 setup: 20,000 paid before any goods');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.remove(:fresh), 'SUPPLIER_OWES_US', 'RS04 removed while they owe 20,000 back');
SELECT is(pg_temp.direct(format('UPDATE public.supplier SET is_deleted = true, deleted_at = now() WHERE id_business = 901 AND id = %s', :fresh)),
  'SUPPLIER_OWES_US', 'RS04 the same written straight into the table');

-- RS05 allowed once nothing is open: the 20,000 given back, then removed
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 20000, 5000, 'card')$$, :adv),
  'RS05 setup: Fresh Farms gives the 20,000 back');
SELECT atk.allowed(atk.staff(901, 5003), pg_temp.remove(:fresh), 'RS05 allowed: removed with nothing open');
SELECT is((SELECT is_deleted FROM public.supplier WHERE id_business = 901 AND id = :fresh), true, 'RS05 Fresh Farms is removed');

-- RS06 refused, nothing saved: nothing changes a removed supplier's invoices any more
SELECT (SELECT id FROM public.invoice_transaction WHERE id_business = 901 AND id_invoice = :inv AND type = 'payment' AND amount = 100000) AS pay \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 50000, 5000, 'card')$$, :inv),
  'SUPPLIER_REMOVED', 'RS06 a refund of 50,000 on their paid invoice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_invoice_transaction(%s, 'wrong', gen_random_uuid())$$, :pay),
  'SUPPLIER_REMOVED', 'RS06 their payment cancelled');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 2, 20000, 'purchase', %s)$$, :inv),
  'SUPPLIER_REMOVED', 'RS06 more goods received on their invoice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.correct_batch(%s, 10, 120000, 'typed wrong')$$, :batch),
  'SUPPLIER_REMOVED', 'RS06 their batch corrected up');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :fresh),
  'NOT_FOUND', 'RS06 a new invoice for them');

-- RS07 refused: the same written straight into the tables
SELECT is(pg_temp.direct(format($$INSERT INTO public.invoice (id_business, id_supplier, id_currency, exchange_rate) VALUES (901, %s, 5000, 1)$$, :fresh)),
  'SUPPLIER_REMOVED', 'RS07 an invoice for them inserted straight into the table');
SELECT is(pg_temp.direct(format('UPDATE public.invoice SET amount_paid = 50000 WHERE id_business = 901 AND id = %s', :inv)),
  'SUPPLIER_REMOVED', 'RS07 what is paid on their invoice changed straight in the table');

-- RS08 the nightly recount writes the true values whatever they are
SELECT set_config('app.reconcile', 'on', true);
SELECT is(pg_temp.direct(format('UPDATE public.invoice SET amount_paid = 50000 WHERE id_business = 901 AND id = %s', :inv)),
  'saved', 'RS08 allowed: the nightly recount (app.reconcile)');
SELECT set_config('app.reconcile', '', true);

-- RS09 another business's supplier with the same id is untouched (BUSINESS ISOLATION): 902's Al-Noor still takes goods
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 750, 'purchase', 5000)$$,
  'RS09 allowed: another business''s invoice 5000');

SELECT is(atk.drift(), '', 'RS01-RS09 every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

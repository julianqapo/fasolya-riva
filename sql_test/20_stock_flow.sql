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
SELECT test.eq((public.read_costs('batch', ARRAY[:batch]::bigint[]) -> 0 ->> 'cost')::bigint, 750::bigint, 'one can costs 750 (the owner reads it through read_costs, COST READ RULE)');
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
SELECT test.expect_error($$SELECT public.receive_stock(gen_random_uuid(), 1001, 5, 100, 'production')$$, 'PRODUCT_IS_PREPARED');
SELECT test.expect_error($$SELECT public.receive_stock(gen_random_uuid(), 1000, 5, -100, 'production')$$, 'NEGATIVE_VALUE');
SELECT test.expect_error($$SELECT public.correct_batch($$ || :batch || $$, 3, 2250)$$, 'BATCH_TOO_SMALL');
SELECT test.expect_error($$SELECT public.delete_unused_batch($$ || :batch || $$)$$, 'BATCH_HAS_MOVEMENTS');
-- "3 cartons for 10,000" on the paper: the invoice is 10,000 and paying exactly that goes through (before 0087: 9,999, OVERPAY)
SELECT (public.create_invoice(gen_random_uuid(), 1000, 1000) ->> 'id_invoice')::bigint AS inv3 \gset
SELECT public.receive_stock(gen_random_uuid(), 1000, 3, 10000, 'purchase', :inv3);
SELECT test.eq((SELECT final_total FROM public.invoice WHERE id_business = 1 AND id = :inv3), 10000::bigint, 'the invoice matches the paper');
SELECT public.record_invoice_payment(gen_random_uuid(), :inv3, 'payment', 10000, 1000, 'card');
SELECT test.eq((SELECT is_paid FROM public.invoice WHERE id_business = 1 AND id = :inv3), true, 'paid exactly, nothing left owed');
RESET ROLE;
-- Adam's waiter has no stock permission
SELECT test.login(2, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.record_damage(gen_random_uuid(), 1000, 1)$$, 'NO_PERMISSION');
RESET ROLE;

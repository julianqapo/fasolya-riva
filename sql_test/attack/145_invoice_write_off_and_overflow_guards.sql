-- sql_test/attack/145_invoice_write_off_and_overflow_guards.sql — 0433 + 0434:
-- 1. Foreign-currency supplier invoice write_off uses the cent-step rounding cap just like payment (CENT STEP RULE).
-- 2. Post-conversion amounts in all four fill_base triggers (reservation_transaction, invoice_transaction base & invoice
--    currency, expenditure, add_take_money) raise NUMBER_TOO_BIG instead of raw 22003 numeric field overflow.
-- 3. Cumulative bill totals and profits in fn_reservation_apply_line raise NUMBER_TOO_BIG instead of raw 22003 overflow.
-- 4. fn_reconcile_fix always resets app.reconcile before returning (both on true and false returns) so trigger guards
--    stay enforced for the rest of the transaction.
-- Restaurant 901: base IQD 5000, USD 5001 (rate 1,310); supplier 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- ── IW01: foreign-currency invoice write_off cent-step snap (fails before 0433 with OVERPAY) ────────────────────────
-- IQD invoice for 15,000 IQD (product 5000 bought): 15,000 / 1,310 = 11.45038... USD.
-- $11.45 = 14,999.50 IQD (< 15,000); $11.46 = 15,012.60 IQD (> 15,000, within 1 cent step).
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv1 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 15000, %s)$$, :inv1),
  'IW01 setup: 15,000 IQD invoice');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'write_off', 11.46, 5001, NULL, 'supplier forgave')$$, :inv1),
  'IW01: $11.46 write_off on 15,000 IQD invoice snaps cleanly instead of OVERPAY');
SELECT is((SELECT amount_in_invoice_currency FROM public.invoice_transaction WHERE id_business = 901 AND id_invoice = :inv1 AND type = 'write_off'),
  15000::numeric, 'IW01: write_off settles exact 15,000 IQD remainder');
SELECT is((SELECT is_paid FROM public.invoice WHERE id_business = 901 AND id = :inv1), true, 'IW01: invoice is marked paid');
-- $11.47 (one cent above $11.46, where $11.46 already covers 15,000) is still refused with OVERPAY
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv1b \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 15000, %s)$$, :inv1b),
  'IW01b setup: 15,000 IQD invoice');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'write_off', 11.47, 5001, NULL, 'too much')$$, :inv1b),
  'OVERPAY', 'IW01b: $11.47 write_off (more than 1 cent over) is still refused with OVERPAY');

-- ── OF01: post-conversion NUMBER_TOO_BIG across all four fill_base triggers (fails before 0433 with raw 22003) ──────
-- Legal amount 10^14 * legal rate 1,310 = 1.31 * 10^17 (> 10^15 limit and > NUMERIC(19,3))
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b_of \gset
SELECT atk.val(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b_of));
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_payment(gen_random_uuid(), %s, 100000000000000, 5001, 'card')$$, :b_of),
  'NUMBER_TOO_BIG', 'OF01: reservation_transaction post-conversion overflow raises NUMBER_TOO_BIG (not 22003)');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100000000000000, 5001)$$,
  'NUMBER_TOO_BIG', 'OF01: add_take_money post-conversion overflow raises NUMBER_TOO_BIG (not 22003)');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'OverflowTest')$$) ->> 'id')::bigint AS exp_type \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 100000000000000, 5001, 'card', NULL, 'big')$$, :exp_type),
  'NUMBER_TOO_BIG', 'OF01: expenditure post-conversion overflow raises NUMBER_TOO_BIG (not 22003)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 100000000000000, 5001, 'card')$$, :inv1b),
  'NUMBER_TOO_BIG', 'OF01: invoice_transaction base-conversion overflow raises NUMBER_TOO_BIG (not 22003)');
-- invoice_transaction invoice-currency conversion overflow: weak invoice currency (rate 0.001) with large base payment
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('WKC', 'W')$$) ->> 'id')::bigint AS wkc \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1000, 'units_per_base')$$, :wkc),
  'OF01 setup: weak currency WKC (1 WKC = 0.001 IQD)');
SELECT (atk.val(atk.owner(901), format($$SELECT public.create_invoice(gen_random_uuid(), 5000, %s, NULL)$$, :wkc)) ->> 'id_invoice')::bigint AS inv_wk \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 100000000000000, 5000, 'card')$$, :inv_wk),
  'NUMBER_TOO_BIG', 'OF01: invoice_transaction invoice-currency conversion overflow raises NUMBER_TOO_BIG (not 22003)');

-- ── OF02: cumulative bill total and profit cap in fn_reservation_apply_line (fails before 0433 with raw 22003) ──────
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_product_price(5001, 600000000000000)$$,
  'OF02 setup: dish 5001 priced at 6e14');
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b_sum \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b_sum),
  'OF02 setup: first 6e14 line fits within 10^15');
SELECT atk.refused(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b_sum),
  'NUMBER_TOO_BIG', 'OF02: second 6e14 line pushes bill total to 1.2e15 -> NUMBER_TOO_BIG (not 22003)');
-- restore dish 5001 price so later checks stay clean
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_product_price(5001, 15000)$$, 'OF02 teardown: restore dish 5001 price');

-- ── RF01: fn_reconcile_fix resets app.reconcile on both true and false returns (0434) ───────────────────────────────
SELECT is(public.fn_reconcile_fix(901, 'summary', 5000), false, 'RF01: unchanged summary returns false');
SELECT is(COALESCE(current_setting('app.reconcile', true), ''), '', 'RF01: app.reconcile is reset after false return');
SELECT is(public.fn_reconcile_fix(901, 'unknown_kind', 5000), false, 'RF01: unknown kind returns false');
SELECT is(COALESCE(current_setting('app.reconcile', true), ''), '', 'RF01: app.reconcile is reset after unknown kind');
-- corrupt tips so fn_reconcile_fix makes a real change and returns true
UPDATE public.business_summary SET tips = 999 WHERE id_business = 901 AND id_currency = 5000;
SELECT is(public.fn_reconcile_fix(901, 'summary', 5000), true, 'RF01: corrupted summary returns true');
SELECT is(COALESCE(current_setting('app.reconcile', true), ''), '', 'RF01: app.reconcile is reset after true return');
-- immediately after fn_reconcile_fix in the same transaction, drawer & tips guards remain active
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100, 5000)$$,
  'RF01 setup: put 100 cash in drawer (tips still 0)');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5000, true)$$,
  'TIPS_EXCEEDED', 'RF01: tips guard still active right after fn_reconcile_fix');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), %s, 5000)$$,
  -((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) + 1)),
  'INSUFFICIENT_FUNDS', 'RF01: cash drawer guard still active right after fn_reconcile_fix');

SELECT * FROM finish();
ROLLBACK;

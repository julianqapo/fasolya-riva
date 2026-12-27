-- sql_test/attack/147_money_rounding_and_supplier_refund_guards.sql — 0436:
-- 1. Cross-currency cent-step snapping never fires when nothing is left to pay on a bill (final_total - paid <= 0)
--    or when open debt is 0: overpayment credit is preserved and DEBT_OVERPAY cannot be bypassed to swap drawer cash.
-- 2. Supplier refunds and cancelled supplier payments cannot exceed actual money paid (excluding write_off), both
--    through RPCs and on direct table inserts (DATABASE IS THE GATE RULE).
-- 3. Foreign-currency supplier refunds apply the symmetric 1-cent rounding cap against refundable money paid,
--    allowing exact full refunds without REFUND_TOO_BIG or stuck pennies.
-- Restaurant 901: base IQD 5000, USD 5001 (rate 1,310); dish 5001 at 15,000; bought product 5000; supplier 5000;
-- customer 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 200000, 5000)$$,
  '0436 setup: 200,000 IQD in drawer');
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 500, 5001)$$,
  '0436 setup: $500 USD in drawer');

-- ── MR01: overpaid open bill + base payment with foreign change preserves overpayment credit (fails before 0436) ───
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15003, 5000, 'cash')$$, :b1),
  'MR01 setup: bill 15,000 overpaid by 3 IQD (paid = 15,003)');
-- 20,000 IQD cash with $15.26 USD (19,990.6 IQD) change = +9.4 IQD net paid (before 0436: change snapped to -20,003 -> paid dropped to 15,000)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 15.26, 5001)$$, :b1),
  'MR01: 20,000 IQD + $15.26 change on already-overpaid open bill');
SELECT is((SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = :b1), 15012.4::numeric,
  'MR01: overpayment credit preserved (+9.4 net -> 15,012.4, not dropped to 15,000)');

-- ── MR02: overpaid open bill + foreign payment with base change preserves overpayment credit (fails before 0436) ───
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b2 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b2));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15003, 5000, 'cash')$$, :b2),
  'MR02 setup: bill 15,000 overpaid by 3 IQD (paid = 15,003)');
-- $10 USD (13,100 IQD) with 13,090 IQD change = +10 IQD net paid (before 0436: payment snapped to 13,087 -> paid dropped to 15,000)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 10, 5001, 'cash', 13090, 5000)$$, :b2),
  'MR02: $10 USD + 13,090 IQD change on already-overpaid open bill');
SELECT is((SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = :b2), 15013::numeric,
  'MR02: overpayment credit preserved (+10 net -> 15,013, not dropped to 15,000)');

-- ── MR03: already-paid (0 left) open bill + foreign payment with base change credits net payment (fails before 0436)
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b3 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b3));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b3),
  'MR03 setup: bill paid to exact 0 left');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 10, 5001, 'cash', 13095, 5000)$$, :b3),
  'MR03: $10 USD (13,100) + 13,095 IQD change on 0-left open bill');
SELECT is((SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = :b3), 15005::numeric,
  'MR03: bill records real +5 IQD overpayment credit instead of snapping to 15,000');

-- ── MR04: 0-debt bill refuses record_debt_payment with cross-currency change (fails before 0436: bypassed DEBT_OVERPAY)
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS iqd0,
       (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd0 \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 15.26, 5001)$$, :b3),
  'DEBT_OVERPAY', 'MR04a: 20,000 IQD + $15.26 change on 0-debt bill refused (cannot swap drawers)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 10, 5001, 'cash', NULL, 13095, 5000)$$, :b3),
  'DEBT_OVERPAY', 'MR04b: $10 USD + 13,095 IQD change on 0-debt bill refused (cannot swap drawers)');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :iqd0::numeric,
  'MR04: IQD drawer unchanged');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), :usd0::numeric,
  'MR04: USD drawer unchanged');

-- ── MR05: DATABASE IS THE GATE — direct table insert with app.payment_change_base on 0-debt bill still refused ─────
SELECT set_config('app.payment_change_base', '20000', true);
SELECT throws_ok(
  format($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount, amount_in_base_currency, id_business_customer, id_staff)
           VALUES (901, %s, 5000, 1, 'debt_payment', 'cash', 20000, 0, 5000, 5003)$$, :b3),
  '23514', NULL, 'MR05: direct table insert on 0-debt bill with app.payment_change_base refused by trigger');
SELECT set_config('app.payment_change_base', '', true);

-- ── SR01: supplier refund on a write_off-only invoice refused with REFUND_TOO_BIG (fails before 0436) ──────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv_wo \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100000, %s)$$, :inv_wo),
  'SR01 setup: 100,000 IQD invoice');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'write_off', 100000, 5000, NULL, 'forgiven')$$, :inv_wo)) ->> 'id')::bigint AS wo_id \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 100000, 5000, 'transfer', 'fake refund')$$, :inv_wo),
  'REFUND_TOO_BIG', 'SR01: cannot refund a write_off invoice (no money was paid)');
-- DATABASE IS THE GATE: direct table insert of refund on write_off invoice also refused
SELECT throws_ok(
  format($$INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method, amount, amount_in_base_currency, amount_in_invoice_currency, id_staff)
           VALUES (901, 5000, %s, 5000, 1, 'refund', 'transfer', -1000, 0, 0, 5003)$$, :inv_wo),
  '23514', NULL, 'SR01: direct table insert of refund on write_off invoice refused by trigger');
-- cancelling the write_off itself is still allowed
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_invoice_transaction(%s, 'entered by mistake', gen_random_uuid())$$, :wo_id),
  'SR01: cancelling the write_off itself still works');
SELECT is((SELECT amount_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_wo), 0::numeric,
  'SR01: invoice returns cleanly to 0 paid');

-- ── SR02: mixed payment + write_off caps refunds at money paid and blocks cancelling payment after refund ──────────
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv_mix \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100000, %s)$$, :inv_mix),
  'SR02 setup: 100,000 IQD invoice');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 60000, 5000, 'transfer')$$, :inv_mix)) ->> 'id')::bigint AS pay_mix \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'write_off', 40000, 5000, NULL, 'discount')$$, :inv_mix),
  'SR02 setup: 60,000 paid + 40,000 write_off');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 60001, 5000, 'transfer')$$, :inv_mix),
  'REFUND_TOO_BIG', 'SR02: refund above 60,000 money paid refused even though amount_paid = 100,000');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 60000, 5000, 'transfer')$$, :inv_mix)) ->> 'id')::bigint AS ref_mix \gset
-- cancelling the 60,000 payment while the 60,000 refund stands would make net money paid = -60,000 (fails before 0436)
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_invoice_transaction(%s, 'wrong', gen_random_uuid())$$, :pay_mix),
  'REFUND_TOO_BIG', 'SR02: cancelling payment after refund refused (must cancel refund first)');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_invoice_transaction(%s, 'undo refund', gen_random_uuid())$$, :ref_mix),
  'SR02: cancelling refund first succeeds');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_invoice_transaction(%s, 'undo payment', gen_random_uuid())$$, :pay_mix),
  'SR02: then cancelling payment succeeds');

-- ── SR03: foreign-currency supplier refund cent-step snap (fails before 0436 with REFUND_TOO_BIG) ──────────────────
-- 15,000 IQD invoice paid with $11.46 USD (15,012.6 -> snapped to 15,000 IQD). Refunding $11.46 must snap to -15,000 IQD.
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv_fx \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 15000, %s)$$, :inv_fx)) ->> 'id_product_finish')::bigint AS batch_fx \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 11.46, 5001, 'cash')$$, :inv_fx),
  'SR03 setup: paid 15,000 IQD invoice with $11.46 USD');
-- $11.47 (more than 1 cent above 15,000: $11.46 already covers 15,000) is still refused
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 11.47, 5001, 'cash')$$, :inv_fx),
  'REFUND_TOO_BIG', 'SR03: $11.47 refund (more than 1 cent over) still refused');
-- $11.46 snaps to -15,000 IQD, returning invoice.amount_paid to 0 so unused batch can be deleted
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 11.46, 5001, 'cash')$$, :inv_fx),
  'SR03: $11.46 refund snaps cleanly to -15,000 IQD');
SELECT is((SELECT amount_in_invoice_currency FROM public.invoice_transaction WHERE id_business = 901 AND id_invoice = :inv_fx AND type = 'refund'),
  -15000::numeric, 'SR03: refund settles exact -15,000 IQD');
SELECT is((SELECT amount_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_fx), 0::numeric,
  'SR03: invoice.amount_paid is cleanly 0 (no stuck 0.500 IQD)');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.delete_unused_batch(%s)$$, :batch_fx),
  'SR03: unused batch can now be deleted without OVERPAY');

-- ── SR04: foreign refund snap caps at money paid (excluding write_off) and handles foreign-to-foreign rates ────────
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv_fx2 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 20000, %s)$$, :inv_fx2),
  'SR04 setup: 20,000 IQD invoice');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'write_off', 5000, 5000, NULL, 'allowance')$$, :inv_fx2),
  'SR04 setup: 5,000 IQD write_off');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 11.46, 5001, 'cash')$$, :inv_fx2),
  'SR04 setup: remaining 15,000 IQD paid with $11.46 USD');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 11.46, 5001, 'cash')$$, :inv_fx2),
  'SR04: refunding $11.46 snaps to -15,000 money paid, leaving 5,000 write_off intact');
SELECT is((SELECT amount_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_fx2), 5000::numeric,
  'SR04: invoice.amount_paid equals remaining 5,000 write_off');

-- foreign-to-foreign (USD invoice refunded in EUR) + 1:1 non-base currency never snaps + sub-0.01 refund never snaps
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('EUR', '€')$$) ->> 'id')::bigint AS eur \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1500, 'base_per_unit')$$, :eur),
  'SR04b setup: 1 EUR = 1,500 IQD (USD = 1,310 IQD)');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5001, NULL)$$) ->> 'id_invoice')::bigint AS inv_usd \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100, %s)$$, :inv_usd),
  'SR04b setup: $100 USD invoice');
-- 100 USD * 1,310 / 1,500 = 87.3333... EUR -> 87.34 EUR = 100.008 USD (snaps to 100); 87.33 EUR = 99.996 USD
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 87.34, %s, 'transfer')$$, :inv_usd, :eur),
  'SR04b setup: pay $100 USD invoice with 87.34 EUR');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 87.34, %s, 'transfer')$$, :inv_usd, :eur),
  'SR04b: refunding 87.34 EUR on $100 USD invoice snaps cleanly to -$100 USD');
SELECT is((SELECT amount_paid FROM public.invoice WHERE id_business = 901 AND id = :inv_usd), 0::numeric,
  'SR04b: USD invoice back to 0 paid');

-- 1:1 equal-rate non-base currency does not snap on refund
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('EQC', 'E')$$) ->> 'id')::bigint AS eqc \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1310, 'base_per_unit')$$, :eqc),
  'SR04c setup: 1 EQC = 1,310 IQD (same rate as USD)');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 10.005, 5001, 'transfer')$$, :inv_usd),
  'SR04c setup: pay $10.005 USD');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'refund', 10.01, %s, 'transfer')$$, :inv_usd, :eqc),
  'REFUND_TOO_BIG', 'SR04c: equal-rate currency refund of 10.01 EQC against 10.005 USD does not snap');

SELECT * FROM finish();
ROLLBACK;

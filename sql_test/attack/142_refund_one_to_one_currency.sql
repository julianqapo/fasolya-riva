-- sql_test/attack/142_refund_one_to_one_currency.sql — CENT STEP RULE / REFUND CURRENCY RULE (0430):
-- a non-base active currency pegged 1:1 to the base currency (exchange_rate = 1, e.g. USDT on a USD base) keeps exact
-- 3-decimal amounts in fn_refund_money and refund_overpayment, matching fn_take_payment (0417) and fill_base (which skips
-- app.refund_base snapping when exchange_rate = 1). Before 0430, refunding 5.005 or returning 10.005 of a 20.005
-- overpayment rounded up to 5.01 / 10.01, breaking closed-bill refunds (BILL_UNPAID / REFUND_MORE_THAN_PAID) and
-- subtracting 0.005 too much from overpayment balances.
-- Restaurant 901: base 5000; dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Add a second currency pegged 1:1 to base (exchange_rate = 1)
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('UST', '₮')$$) ->> 'id')::bigint AS ust \gset
-- No rate set yet: refund_overpayment and refund_bill must still refuse with RATE_MISSING
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b0 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b0));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b0),
  'OO00 setup: closed bill');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5.005, 'card', 'no rate yet', NULL, %s)$$, :b0, :ust),
  'RATE_MISSING', 'OO00: 1:1 candidate with no rate yet is refused RATE_MISSING');

-- Set exact 1:1 rate and fund cash drawer in UST
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1, 'base_per_unit')$$, :ust),
  'OO01 setup: 1 UST = 1 base');
SELECT atk.val(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 1000, %s)$$, :ust));

-- ── OO01: partial 3-decimal refund on closed bill in 1:1 foreign currency (fails before 0430: BILL_CLOSED / BILL_UNPAID) ─
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5.005, 'cash', 'exact 3-dec refund', NULL, %s)$$, :b0, :ust))
  -> 'money_back' -> 'refund_money' ->> 'amount')::numeric AS ref1 \gset
SELECT is(:ref1::numeric, 5.005::numeric, 'OO01: refunding 5.005 base in 1:1 currency hands back exact 5.005 (not 5.01)');
SELECT is((SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = :b0), 0::numeric,
  'OO01: closed bill remains balanced');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = :ust), 994.995::numeric,
  'OO01: 1:1 currency cash drawer lowered by exact 5.005');

-- ── OO02: overpaid open bill with 3-decimal extra closed in 1:1 foreign currency ───────────────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b1),
  'OO02 setup: paid 15,000 cash');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_discount(%s, NULL, 'amount', 10.005)$$, :b1),
  'OO02 setup: 10.005 discount leaves bill 10.005 overpaid');
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash', p_refund_id_currency => %s)$$, :b1, :ust))
  -> 'settled' -> 'refund_money' ->> 'amount')::numeric AS ref2 \gset
SELECT is(:ref2::numeric, 10.005::numeric, 'OO02: close_bill overpaid refund in 1:1 currency hands back exact 10.005');
SELECT is((SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 0::numeric,
  'OO02: closed bill balanced');

-- ── OO03: refund_overpayment in 1:1 foreign currency with 3-decimal partial and full returns ───────────────────────────
-- Before 0430: returning 10.005 of 20.005 deducted 10.010 leaving 9.995; returning the remaining 10.000 then failed REFUND_MORE_THAN_PAID.
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
  amount, amount_in_base_currency, id_staff, note)
VALUES (901, :b0, 5000, 1, 'overpayment', 'card', 20.005, 0, NULL, 'Test · 3-dec overpayment');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 10.005, 'cash', 'first half', %s)$$, :b0, :ust))
  -> 'refund_money' ->> 'amount')::numeric AS op1 \gset
SELECT is(:op1::numeric, 10.005::numeric, 'OO03: partial overpayment return in 1:1 currency hands back exact 10.005');
SELECT is((SELECT (e ->> 'overpaid')::numeric FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) e
            WHERE (e ->> 'id_reservation')::bigint = :b0), 10.000::numeric,
  'OO03: remaining overpayment balance is exact 10.000 (not 9.995)');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 10.000, 'card', 'rest', %s)$$, :b0, :ust))
  -> 'refund_money' ->> 'amount')::numeric AS op2 \gset
SELECT is(:op2::numeric, 10.000::numeric, 'OO03: remaining 10.000 overpayment returned cleanly');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) e
            WHERE (e ->> 'id_reservation')::bigint = :b0), 0::bigint,
  'OO03: overpayment balance zeroes out completely');

-- Full 3-decimal single return (e.g. 0.005) also works without rounding to 0.01 and failing REFUND_MORE_THAN_PAID
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
  amount, amount_in_base_currency, id_staff, note)
VALUES (901, :b0, 5000, 1, 'overpayment', 'card', 0.005, 0, NULL, 'Test · tiny overpayment');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 0.005, 'cash', 'tiny exact', %s)$$, :b0, :ust))
  -> 'refund_money' ->> 'amount')::numeric AS op3 \gset
SELECT is(:op3::numeric, 0.005::numeric, 'OO04: tiny 0.005 overpayment return in 1:1 currency succeeds with exact 0.005');

SELECT * FROM finish();
ROLLBACK;

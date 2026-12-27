-- sql_test/attack/141_overpayment_on_reservation.sql — type = 'overpayment' on reservation_transaction (0423–0426):
-- late online payments stay on the reservation itself (never add_take_money), leave reservation.paid and sales reports
-- untouched, appear in list_overpaid_bills(), and are returned in cash (lowering business_summary.balance) or card/transfer
-- via refund_overpayment even when the bill is closed.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Fund base drawer so cash returns have balance
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 50000, 5000)$$);

-- Close a 15,000 takeaway bill in cash
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b1),
  'OP01 setup: closed 15,000 bill');
SELECT (atk.val(atk.owner(901), format('SELECT public.report_period_sales(%L)', now() - interval '1 hour')) ->> 'total')::numeric AS sales0 \gset
SELECT balance AS bal0 FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 \gset

-- ── OP01: record a late 18,000 online overpayment on the closed bill (type = 'overpayment', card) ─────────────────────
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
  amount, amount_in_base_currency, id_staff, note)
VALUES (901, :b1, 5000, 1, 'overpayment', 'card', 18000, 0, NULL, 'ZainCash · online payment 812')
RETURNING id AS op_id \gset

SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 15000::numeric,
  'OP01: reservation.paid stays balanced at 15,000');
SELECT is((atk.val(atk.owner(901), format('SELECT public.report_period_sales(%L)', now() - interval '1 hour')) ->> 'total')::numeric,
  :sales0::numeric, 'OP01: sales report unchanged by overpayment');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :bal0::numeric,
  'OP01: card overpayment leaves cash drawer unchanged');
SELECT is((SELECT (elem ->> 'overpaid')::numeric FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) elem
            WHERE (elem ->> 'id_reservation')::bigint = :b1), 18000::numeric,
  'OP01: list_overpaid_bills shows 18,000 unreturned on the closed bill');

-- ── OP02: positive overpayment cannot be edited via correct_transaction or cancelled via cancel_transaction ──────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, NULL, NULL, 'try edit')$$, :op_id),
  'INVALID_VALUE', 'OP02: correct_transaction refuses editing overpayment row');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'try cancel', gen_random_uuid())$$, :op_id),
  'INVALID_VALUE', 'OP02: cancel_transaction refuses cancelling positive overpayment row');

-- ── OP03: return 10,000 in cash from drawer on the closed bill ───────────────────────────────────────────────────────
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 10000, 'cash', 'returned cash to Sara')$$, :b1),
  'OP03: refund_overpayment returns 10,000 in cash on closed bill');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), (:bal0 - 10000)::numeric,
  'OP03: cash drawer lowered by 10,000');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 15000::numeric,
  'OP03: reservation.paid still 15,000');
SELECT is((atk.val(atk.owner(901), format('SELECT public.report_period_sales(%L)', now() - interval '1 hour')) ->> 'total')::numeric,
  :sales0::numeric, 'OP03: sales report still unchanged after overpayment return');

-- ── OP04: cannot return more than remaining 8,000 overpayment ────────────────────────────────────────────────────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 9000, 'cash', 'too much')$$, :b1),
  'REFUND_MORE_THAN_PAID', 'OP04: refund_overpayment refuses returning more than unreturned overpayment');

-- ── OP05: return remaining 8,000 via card (provider app) leaves cash drawer unchanged and clears list ────────────────
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 8000, 'card', 'sent back in ZainCash app')$$, :b1),
  'OP05: refund_overpayment returns remaining 8,000 by card');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), (:bal0 - 10000)::numeric,
  'OP05: card return does not touch cash drawer');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) elem
            WHERE (elem ->> 'id_reservation')::bigint = :b1), 0::bigint,
  'OP05: bill cleared from list_overpaid_bills once fully returned');

-- ── OP06: foreign-currency return (5,000 base in USD at 1,310 -> $3.82) snaps cleanly to exact 5,000 base ────────────
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)$$);
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
  amount, amount_in_base_currency, id_staff, note)
VALUES (901, :b1, 5000, 1, 'overpayment', 'card', 5000, 0, NULL, 'Qi Card · online payment 813');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 5000, 'cash', 'USD cash back', 5001)$$, :b1))
  -> 'refund_money' ->> 'amount')::numeric AS usd_out \gset
SELECT is(:usd_out::numeric, 3.82::numeric, 'OP06: 5,000 base overpayment returned in USD hands back exact $3.82');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) elem
            WHERE (elem ->> 'id_reservation')::bigint = :b1), 0::bigint,
  'OP06: foreign-currency return zeroes base overpayment balance cleanly');

-- ── OP07: cancelling an overpayment return keeps the original online payment note in list_overpaid_bills ────────────
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
  amount, amount_in_base_currency, id_staff, note)
VALUES (901, :b1, 5000, 1, 'overpayment', 'card', 2000, 0, NULL, 'FastPay · online payment 814');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_overpayment(gen_random_uuid(), %s, 2000, 'cash', 'wrong way')$$, :b1)) ->> 'id')::bigint AS ret7 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'undo return', gen_random_uuid())$$, :ret7),
  'OP07: cancelling an overpayment return restores the 2,000 overpayment');
SELECT is((SELECT elem ->> 'note' FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.list_overpaid_bills()$$)) elem
            WHERE (elem ->> 'id_reservation')::bigint = :b1),
  'FastPay · online payment 814', 'OP07: list_overpaid_bills keeps original payment note, not the cancellation reversal');

SELECT * FROM finish();
ROLLBACK;

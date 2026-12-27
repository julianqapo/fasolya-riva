-- sql_test/attack/139_zero_base_money_guard.sql — ROUNDING RULE (0421): a non-zero money entry in a weak foreign
-- currency whose converted base amount (or invoice-currency settlement) rounds to 0.000 is refused with INVALID_VALUE
-- across all four money tables, and any legacy zero-base row can still be reversed without a raw check_violation.
-- Restaurant 901: base 5000, USD 5001 (1 USD = 1,310 base); dish 5001 at 15,000; supplier 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Weak currency: 1 base = 1,310 WKC (rate = 0.000763358778626; 0.50 WKC -> 0.000 base)
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('WKC', 'W')$$) ->> 'id')::bigint AS wkc \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1310, 'units_per_base')$$, :wkc),
  'ZB01 setup: 1 base = 1,310 WKC');
SELECT atk.val(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 5000, %s)$$, :wkc));
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 1000, 5000)$$);
SELECT (atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'Test')$$) ->> 'id')::bigint AS etype \gset

-- ── ZB01: add_take_money refuses 0.50 WKC (rounds to 0.000 base) with INVALID_VALUE ──────────────────────────────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 0.5, %s)$$, :wkc),
  'INVALID_VALUE', 'ZB01: add_take_money refuses tiny weak-currency deposit converting to 0 base');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), -0.5, %s)$$, :wkc),
  'INVALID_VALUE', 'ZB01: add_take_money refuses tiny weak-currency withdrawal converting to 0 base');

-- ── ZB02: expenditure refuses 0.50 WKC (rounds to 0.000 base) with INVALID_VALUE ─────────────────────────────────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 0.5, %s, 'cash', NULL, 'test')$$, :etype, :wkc),
  'INVALID_VALUE', 'ZB02: expenditure refuses tiny weak-currency amount converting to 0 base');

-- ── ZB03: bill payment refuses 0.50 WKC (rounds to 0.000 base) with INVALID_VALUE ────────────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 0.5, %s, 'cash')$$, :b1, :wkc),
  'INVALID_VALUE', 'ZB03: bill payment refuses tiny weak-currency amount converting to 0 base');

-- ── ZB04: invoice payment refuses 0.50 WKC (0 base) AND 0.50 base on a USD invoice (0 invoice currency) ──────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5001, NULL)$$) ->> 'id_invoice')::bigint AS inv1 \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 0.5, %s, 'cash')$$, :inv1, :wkc),
  'INVALID_VALUE', 'ZB04: invoice payment refuses tiny weak-currency amount converting to 0 base');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 0.5, 5000, 'cash')$$, :inv1),
  'INVALID_VALUE', 'ZB04: invoice payment refuses tiny base amount converting to 0 in USD invoice currency');

-- ── ZB05: a legacy zero-base row can be reversed cleanly without hitting base_sign_check ─────────────────────────────
SET LOCAL session_replication_role = replica;
INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, amount, amount_in_base_currency, id_staff, note)
VALUES (901, :wkc, 0.000763358778626, 0.5, 0, (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'legacy')
RETURNING id AS leg \gset
UPDATE public.business_summary SET balance = balance + 0.5 WHERE id_business = 901 AND id_currency = :wkc;
SET LOCAL session_replication_role = origin;
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_add_take_money(%s, 'undo legacy', gen_random_uuid())$$, :leg),
  'ZB05: cancelling a legacy zero-base row succeeds cleanly (symmetric base_sign_check)');

SELECT * FROM finish();
ROLLBACK;

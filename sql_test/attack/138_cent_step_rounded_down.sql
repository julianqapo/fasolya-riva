-- sql_test/attack/138_cent_step_rounded_down.sql — CENT STEP RULE (0420): when unrounded ceiling adds a cent whose
-- fn_to_base overshoots the target while one cent less already rounds to the target (e.g. $1.19 USD at 1 USD = 1.37 CAD),
-- fn_refund_money and fn_take_payment step down to the exact cent so fill_base never leaves an uncapped overshoot.
-- Restaurant 901: base 5000; dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Medium foreign currency: 1 base = 1.37 CAD (rate = round(1/1.37, 15) = 0.729927007299270)
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('CAD', 'C$')$$) ->> 'id')::bigint AS cad \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1.37, 'units_per_base')$$, :cad),
  'CS01 setup: 1 base = 1.37 CAD');
SELECT atk.val(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 1000, %s)$$, :cad));

-- ── CS01: refunding 1.19 base in CAD hands back 1.63 CAD (-1.190 base), keeping closed bill balanced ─────────────────
-- Fails before 0420 with BILL_CLOSED: 1.64 CAD saved -1.197 because fn_to_base(1.63, rate) = 1.190 was not < 1.19.
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b1),
  'CS01 setup: closed bill');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 1.19, 'cash', 'partial', NULL, %s)$$, :b1, :cad))
  -> 'money_back' -> 'refund_money' ->> 'amount')::numeric AS ref1 \gset
SELECT is(:ref1::numeric, 1.63::numeric, 'CS01: refunding 1.19 base in CAD hands back exact 1.63 CAD (not 1.64)');
SELECT is((SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 0::numeric,
  'CS01: closed bill stays balanced after CAD refund');

-- ── CS02: keep_change closing 1.19 left with 2.00 CAD splits exact 1.63 payment + 0.37 tip ───────────────────────────
-- Fails before 0420 with PAID_TOO_MUCH: 1.64 CAD saved 1.197 instead of 1.190 and shorted the tip to 0.36.
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b2 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b2));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 14998.81, 5000, 'cash')$$, :b2),
  'CS02 setup: 1.19 base left');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 2, %s, 'cash', p_keep_change => true)$$, :b2, :cad),
  'CS02: 2 CAD keep_change closes 1.19 base left');
SELECT is((SELECT string_agg(type || ':' || trim_scale(amount), ' ' ORDER BY id) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b2 AND id_currency = :cad),
  'payment:1.63 tip:0.37', 'CS02: exact 1.63 payment + 0.37 tip');

-- ── CS03: cross-currency change of 1.63 CAD on 1.19 extra closes cleanly with 0 drift ────────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b3 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b3));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15001.19, 5000, 'cash', p_change_amount => 1.63, p_change_id_currency => %s)$$, :b3, :cad),
  'CS03: 15,001.19 base with 1.63 CAD change closes bill cleanly');

SELECT * FROM finish();
ROLLBACK;

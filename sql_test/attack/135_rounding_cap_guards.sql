-- sql_test/attack/135_rounding_cap_guards.sql — CENT STEP RULE (0417): rounding caps never apply in the base currency
-- (rate = 1), never when nothing is left (v_left <= 0), and never when amount < 0.01 (so amount - 0.01 never goes negative
-- and produces 0 credit or a raw check_violation). Keep-the-change in the base currency splits 3-decimal totals exactly.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; supplier 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill_3dec() RETURNS bigint LANGUAGE plpgsql AS $fn$
DECLARE v bigint;
BEGIN
  -- 15,000 - 0.005 discount = 14,999.995 (3-decimal base total)
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  PERFORM atk.val(atk.owner(901), format($$SELECT public.set_discount(%s, NULL, 'amount', 0.005)$$, v));
  RETURN v;
END $fn$;

-- ── RG01: base currency (rate = 1) never silently clamps 15,000 down to 14,999.995 ───────────────────────────────────
SELECT pg_temp.bill_3dec() AS b1 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b1),
  'RG01: 15,000 base cash on 14,999.995 bill recorded');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b1 AND type = 'payment'), 15000::numeric,
  'RG01: base payment keeps its full 15,000 (not silently clamped to 14,999.995)');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b1), 15000::numeric,
  'RG01: bill shows 0.005 overpaid, matching the cash drawer');

-- ── RG02: keep-the-change in base currency splits 3-decimal total exactly into payment + tip ─────────────────────────
SELECT pg_temp.bill_3dec() AS b2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash', p_keep_change => true)$$, :b2),
  'RG02: 15,000 keep_change on 14,999.995 bill closes cleanly');
SELECT is((SELECT string_agg(type || ':' || trim_scale(amount) || '/' || trim_scale(amount_in_base_currency), ' ' ORDER BY id)
             FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b2),
  'payment:14999.995/14999.995 tip:0.005/0.005',
  'RG02: exact 14,999.995 payment + 0.005 tip (drawer balance + tips = 15,000, zero drift)');

-- ── RG03: sub-0.01 foreign payment (0.005 USD = 6.55 IQD) on a 0-left or overpaid bill keeps its real value ──────────
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b3 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b3));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :b3),
  'RG03 setup: bill paid to 0 left');
-- fails before 0417: 0.005 - 0.01 = -0.005 < 0 set amount_in_base_currency := 0 (0 credit while USD drawer gained 0.005)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 0.005, 5001, 'cash')$$, :b3),
  'RG03: 0.005 USD on 0-left open bill recorded');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b3 AND id_currency = 5001), 6.55::numeric,
  'RG03: keeps real 6.55 IQD value instead of clamping to 0');
-- second 0.005 USD when v_left is already negative (-6.55): fails before 0417 with raw check_violation (negative base)
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 0.001, 5001, 'cash')$$, :b3),
  'RG03: 0.001 USD on overpaid open bill does not crash with negative base');

-- ── RG04: $0.01 (1 cent) still caps properly when covering a tiny remainder (< 13.10 IQD) ────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b4 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b4));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 14995, 5000, 'cash')$$, :b4),
  'RG04 setup: 5 IQD left');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 0.01, 5001, 'cash')$$, :b4),
  'RG04: $0.01 USD still caps cleanly to the 5 IQD remainder and closes the bill');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :b4), 15000::numeric, 'RG04: bill balanced');

-- ── RG05: sub-0.01 foreign payment on a 0-left supplier invoice does not silently give 0 credit ──────────────────────
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100, 5001)$$);
SELECT (atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000, NULL)$$) ->> 'id_invoice')::bigint AS inv5 \gset
-- advance payment of 0.005 USD (6.55 IQD) on a 0-total IQD invoice: fails before 0417 (amount_in_invoice_currency clamped to 0)
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 0.005, 5001, 'cash')$$, :inv5),
  'RG05: 0.005 USD advance payment on 0-total IQD invoice recorded');
SELECT is((SELECT amount_in_invoice_currency FROM public.invoice_transaction
            WHERE id_business = 901 AND id_invoice = :inv5), 6.55::numeric,
  'RG05: invoice gets full 6.55 IQD credit instead of 0');

SELECT * FROM finish();
ROLLBACK;

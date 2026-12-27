-- sql_test/attack/136_exact_cent_conversion.sql — CENT STEP RULE (0418): fn_refund_money and fn_take_payment ("keep the
-- change") do not subtract 0.0005 in base units, so strong-base refunds and keep-the-change in weak currencies give exact
-- whole amounts instead of underpaying refunds or shifting sales into staff tips.
-- Restaurant 901: base IQD 5000; dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Weak currency: 1 base unit = 1,310 weak units (rate = round(1/1310, 15) = 0.000763358778626, same ratio as USD -> IQD)
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('WKC', 'W')$$) ->> 'id')::bigint AS wkc \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1310, 'units_per_base')$$, :wkc),
  'EC01 setup: 1 base = 1,310 WKC');
SELECT atk.val(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), 50000000, %s)$$, :wkc));

-- ── EC01: refunding 10 base units in WKC hands back exact 13,100 WKC (fails before 0418: 13,099.35 WKC) ─────────────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :b1),
  'EC01 setup: 15,000 bill closed in base cash');
SELECT (atk.val(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 10, 'cash', 'partial', NULL, %s)$$, :b1, :wkc))
  -> 'money_back' -> 'refund_money' ->> 'amount')::numeric AS ref1 \gset
SELECT is(:ref1::numeric, 13100::numeric, 'EC01: refunding 10 base in WKC returns exact 13,100 (not 13,099.35)');

-- ── EC02: paying 10 base with 15,000 WKC + keep_change splits exact 13,100 payment + 1,900 tip (fails before: .35/.65)
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b2 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b2));
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 14990, 5000, 'cash')$$, :b2),
  'EC02 setup: 10 base left');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, %s, 'cash', p_keep_change => true)$$, :b2, :wkc),
  'EC02: 15,000 WKC keep_change closes 10 base left');
SELECT is((SELECT string_agg(type || ':' || trim_scale(amount), ' ' ORDER BY id) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b2 AND id_currency = :wkc),
  'payment:13100 tip:1900', 'EC02: exact 13,100 payment + 1,900 tip (no 0.65 shifted to tip)');

SELECT * FROM finish();
ROLLBACK;

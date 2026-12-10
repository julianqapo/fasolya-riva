-- sql_test/attack/83_close_money_only_with_payment.sql — MONEY ONLY WITH A PAYMENT (0279): close_bill refuses money sent with
-- the settle way 'debt', 'write_off' or 'split', and saves nothing; before, the money was dropped without an error.
-- Restaurant 901: base IQD 5000, USD 5001; dish 5001 at 15,000; customer 5000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;
SELECT pg_temp.bill() AS b \gset

-- ── MP01: 5,000 cash and the rest on the tab, sent as one 'debt' close: refused, nothing saved ─────────────────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', 5000, 5000, 'cash', p_id_business_customer => 5000)$$, :b),
  'INVALID_VALUE', 'MP01: cash with a debt (fails before: 15,000 on the tab, the 5,000 dropped)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_payment_method => 'card', p_id_business_customer => 5000)$$, :b),
  'INVALID_VALUE', 'MP01: a method with a debt');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_tip_amount => 1000, p_id_business_customer => 5000)$$, :b),
  'INVALID_VALUE', 'MP01: a tip with a debt');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_keep_change => true, p_id_business_customer => 5000)$$, :b),
  'INVALID_VALUE', 'MP01: keep the change with a debt');

-- ── MP02: the same with a write-off and a split ───────────────────────────────────────────────────────────────────
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', 5000, 5000, 'cash', p_note => 'on the house')$$, :b),
  'INVALID_VALUE', 'MP02: cash with a write-off (fails before: all 15,000 written off)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', 5000, 5000, 'cash', p_note => 'x', p_debt_amount => 10000, p_write_off_amount => 5000)$$, :b),
  'INVALID_VALUE', 'MP02: cash with a split');
SELECT atk.refused(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_change_amount => 1, p_change_id_currency => 5001, p_id_business_customer => 5000)$$, :b),
  'INVALID_VALUE', 'MP02: change with a debt');
SELECT is((SELECT is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b), false, 'MP02: the bill is still open');

-- ── MP03: the way the app does it: the 5,000 first, then the rest on the tab (zeros as the app sends them) ─────────
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 5000, 5000, 'cash')$$, :b),
  'MP03: 5,000 cash saved');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', NULL, NULL, NULL, 0, NULL, 0, false, 5000, 'cash')$$, :b),
  'MP03: the rest on the tab, with the zeros the app sends');
SELECT is(trim_scale(public.fn_bill_open_debt(901, :b, 5000)), 10000::numeric, 'MP03: 10,000 on the tab');
SELECT is((SELECT trim_scale(paid) FROM public.reservation WHERE id_business = 901 AND id = :b), 15000::numeric, 'MP03: the bill is settled');

SELECT * FROM finish();
ROLLBACK;

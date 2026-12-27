-- sql_test/attack/77_refund_day_and_weak_currency.sql — two money fixes of 2026-12-09, each tried the way it went wrong:
--   RD01 (0272, REFUND DAY RULE): report_period_sales counts a refund, or items brought back, on the day it was made,
--        never on the day the bill closed; a bill closed in the period counts as it was when it closed.
--   WC01 (0273, CENT STEP RULE): keep the change in a currency far weaker than the base is found in one step, not one
--        cent at a time while every tablet waits.
-- Each "fails before" line names what the old code did.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; staff 5003 'all'.
-- In one test transaction every row gets the same time, so a bill "closed two days ago" is made by closing it, then
-- moving its close and its rows two days back, as the database owner with the triggers off (the way 60_nightly_jobs
-- breaks a cache). Everything done after that is "today".
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a new takeaway bill with p_qty of the 15,000 dish, paid in cash and closed
CREATE FUNCTION pg_temp.closed_bill(p_qty int) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":%s}]'')', v, p_qty));
  PERFORM atk.val(atk.owner(901), format('SELECT public.close_bill(gen_random_uuid(), %s, ''payment'', %s, 5000, ''cash'')', v, 15000 * p_qty));
  RETURN v;
END $$;
-- moves a closed bill, its lines and its money rows p_days back in time
CREATE FUNCTION pg_temp.age(p_bill bigint, p_days int) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  SET LOCAL session_replication_role = replica;
  UPDATE public.reservation SET discharged_at = discharged_at - make_interval(days => p_days), created_at = created_at - make_interval(days => p_days)
   WHERE id_business = 901 AND id = p_bill;
  UPDATE public.reservation_order SET created_at = created_at - make_interval(days => p_days) WHERE id_business = 901 AND id_reservation = p_bill;
  UPDATE public.reservation_transaction SET created_at = created_at - make_interval(days => p_days) WHERE id_business = 901 AND id_reservation = p_bill;
  SET LOCAL session_replication_role = origin;
END $$;
-- the Reports page's sales since p_days ago, as the owner sees them
CREATE FUNCTION pg_temp.sales(p_days numeric) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT atk.val(atk.owner(901), format('SELECT public.report_period_sales(%L)', now() - make_interval(secs => p_days * 86400))) $$;

-- start from a business with no closed bill in the last week, so the numbers below are only these bills
SELECT pg_temp.age(id, 30) FROM public.reservation WHERE id_business = 901 AND is_discharged;
SELECT is(pg_temp.sales(7), '{"bills": 0, "total": 0, "discounts": 0}'::jsonb, 'RD01 setup: no sales in the last week');

-- ── RD01a: a complaint refund (refund_bill) two days after the bill closed ──────────────────────────────────────────
SELECT pg_temp.closed_bill(1) AS rd1 \gset
SELECT pg_temp.age(:rd1, 2);
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 5000, 'cash', 'cold food')$$, :rd1),
  'RD01a setup: 5,000 back in cash today on the 15,000 bill closed two days ago');
SELECT is(pg_temp.sales(1), '{"bills": 0, "total": -5000, "discounts": 5000}'::jsonb,
  'RD01a: today shows the refund as -5,000 and no bill (fails before: today showed 0, nothing)');
SELECT is(pg_temp.sales(3), '{"bills": 1, "total": 10000, "discounts": 5000}'::jsonb,
  'RD01a: the three days show the bill and its refund once: 15,000 - 5,000');
-- the closing day alone, as it closed: 15,000 (fails before: it quietly fell to 10,000)
SELECT is((pg_temp.sales(3)->>'total')::numeric - (pg_temp.sales(1)->>'total')::numeric, 15000::numeric,
  'RD01a: the closing day keeps its 15,000 (fails before: 10,000)');

-- ── RD01b: items brought back (return_items) two days after: 2 dishes, 1 comes back ─────────────────────────────────
SELECT pg_temp.closed_bill(2) AS rd2 \gset
SELECT pg_temp.age(:rd2, 2);
SELECT atk.allowed(atk.owner(901), format($$SELECT public.return_items(gen_random_uuid(), %s,
  jsonb_build_array(jsonb_build_object('id_reservation_order', (SELECT min(id) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = %s), 'quantity', 1)),
  true, 'cash', 'one came back')$$, :rd2, :rd2), 'RD01b setup: one of the two dishes comes back today, 15,000 in cash');
SELECT is(pg_temp.sales(1), '{"bills": 0, "total": -20000, "discounts": 5000}'::jsonb,
  'RD01b: today shows both later changes, -5,000 and -15,000; the dish back is not a discount (fails before: 0)');
SELECT is(pg_temp.sales(3), '{"bills": 2, "total": 25000, "discounts": 5000}'::jsonb,
  'RD01b: the three days: 15,000 + 30,000 closed, -20,000 back');

-- ── RD01c: a bill closed today with nothing back counts as before ────────────────────────────────────────────────────
SELECT pg_temp.closed_bill(1) AS rd3 \gset
SELECT is(pg_temp.sales(1), '{"bills": 1, "total": -5000, "discounts": 5000}'::jsonb,
  'RD01c: today: the new 15,000 bill and the two refunds');
-- a refund on a bill closed today counts once, today
SELECT atk.allowed(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 1000, 'cash', 'late')$$, :rd3),
  'RD01c setup: 1,000 back on today''s bill, the same day');
SELECT is(pg_temp.sales(1), '{"bills": 1, "total": -6000, "discounts": 6000}'::jsonb,
  'RD01c: a refund on a bill closed today counts once, today: 14,000 for the bill (its close and the refund share one moment here)');

-- ── RD01d: the other business is never counted ───────────────────────────────────────────────────────────────────────
SELECT is((SELECT count(*) FROM public.reservation_transaction t JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
            WHERE t.id_business = 902 AND r.is_discharged AND t.created_at > r.discharged_at), 0::bigint,
  'RD01d: 902 has no later change of its own, so 901''s refunds can only show if a join forgot id_business');
SELECT is((atk.val(atk.owner(902), format('SELECT public.report_period_sales(%L)', now() - interval '1 day'))->>'total')::numeric >= 0, true,
  'RD01d: 902''s today has none of 901''s refunds');

-- ── RD01e: still refused without view_reports, and with no time ────────────────────────────────────────────────────
SELECT atk.refused(atk.staff(901, 5002), format('SELECT public.report_period_sales(%L)', now()), 'NO_PERMISSION',
  'RD01e: a login without view_reports reads no sales');
SELECT atk.refused(atk.owner(901), 'SELECT public.report_period_sales(NULL)', 'INVALID_VALUE', 'RD01e: a period needs its start');

-- ── WC01: keep the change in a currency a billion times weaker than the base ─────────────────────────────────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('IRR', 'R')$$) ->> 'id')::bigint AS irr \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1000000000, 'units_per_base')$$, :irr),
  'WC01 setup: 1 IQD = 1,000,000,000 R');
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS wc \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5001,"quantity":1}]')$$, :wc),
  'WC01 setup: one 15,000 dish');
-- the old code walked about 0.05 ÷ 0.000000001 = 50,000,000 cents here: minutes, every tablet waiting
SET LOCAL statement_timeout = '5s';
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000000000000, %s, 'cash', 0, NULL, 0, true)$$, :wc, :irr),
  'WC01: 20,000,000,000,000 R with keep the change is taken at once (fails before: over 5 seconds, cancelled)');
RESET statement_timeout;
SELECT is((SELECT amount FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :wc AND type = 'payment'),
  15000000000000::numeric, 'WC01: the payment is the exact whole cent that covers 15,000 (15,000,000,000,000 R, 0418)');
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :wc AND type = 'payment'),
  15000::numeric, 'WC01: worth exactly the 15,000 left');
SELECT is((SELECT amount FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :wc AND type = 'tip'),
  5000000000000::numeric, 'WC01: the rest is the tip (exact 5,000,000,000,000 R, 0418)');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :wc), 15000::numeric, 'WC01: the bill is paid exactly');

-- the usual dollar case gives the same answer as before (CENT STEP RULE example: 1,572.5 left, $5 handed over)
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS wd \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5001,"quantity":1}]')$$, :wd),
  'WC01 setup: one 15,000 dish');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 13427.5, 5000, 'cash')$$, :wd),
  'WC01 setup: 13,427.5 paid, 1,572.5 left');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 5, 5001, 'cash', 0, NULL, 0, true)$$, :wd),
  'WC01 setup: $5 with keep the change');
SELECT is((SELECT amount FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :wd AND type = 'payment' AND id_currency = 5001),
  1.21::numeric, 'WC01: $1.21 as the rule''s example says ($1.20 is 0.5 short)');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = :wd), 15000::numeric, 'WC01: paid exactly 15,000');

SELECT * FROM finish();
ROLLBACK;

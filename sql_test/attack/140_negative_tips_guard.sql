-- sql_test/attack/140_negative_tips_guard.sql — TIP RULE (0422): trg_business_summary_no_negative_tips and
-- correct_transaction block any drop further below 0 (not only crossing from >= 0), and fn_business_summary_no_negative_tips
-- lets nightly reconciliation (app.reconcile = 'on') write a negative true tips value.
-- Restaurant 901: base 5000; dish 5001 at 15,000; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Fund base drawer so cash balance is never the limiting guard
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)$$);

-- Simulate a synced/drifted negative tips state: true rows sum to -100, stored starts at 0
SET LOCAL session_replication_role = replica;
INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, amount, amount_in_base_currency, id_staff, is_tip_payout, note)
VALUES (901, 5000, 1, -100, -100, (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), true, 'seeded negative tip');
UPDATE public.business_summary SET balance = balance - 100 WHERE id_business = 901 AND id_currency = 5000;
SET LOCAL session_replication_role = origin;

-- ── NT01: fn_reconcile_fix can reconcile tips from 0 down to true -100 (fails before 0422 with TIPS_EXCEEDED) ────────
SELECT is(public.fn_reconcile_fix(901, 'summary', 5000), true, 'NT01: nightly recount reconciles negative true tips');
SELECT is((SELECT tips FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), -100::numeric,
  'NT01: stored tips updated to true -100');

-- ── NT02: already-negative tips cannot be drained further by tip payouts (fails before 0422: OLD >= 0 missed it) ─────
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -500, 5000, true, 'drain')$$,
  'TIPS_EXCEEDED', 'NT02: tip payout refused when tips are already negative');

-- ── NT03: lowering a tip via correct_transaction when tips are already negative is refused with TIPS_EXCEEDED ────────
SELECT (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15050, 5000, 'cash', p_keep_change => true)$$, :b1))
  -> 'settled' ->> 'tip')::bigint AS tip_id \gset
SELECT is((SELECT tips FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), -50::numeric,
  'NT03 setup: adding +50 tip while negative raises tips to -50');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 10, NULL, 'lower tip')$$, :tip_id),
  'TIPS_EXCEEDED', 'NT03: correct_transaction refuses lowering tips further below 0');

SELECT * FROM finish();
ROLLBACK;

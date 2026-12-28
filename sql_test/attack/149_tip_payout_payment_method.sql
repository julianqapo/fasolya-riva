-- sql_test/attack/149_tip_payout_payment_method.sql — PAYMENT METHOD RULE + TIP RULE (0444):
--   1. Tip payouts (add_take_money.is_tip_payout = true) accept payment_method = 'cash', 'card', or 'transfer'.
--      Cash tip payouts lower both business_summary.balance and business_summary.tips; card and transfer tip payouts
--      lower business_summary.tips only, so card/transfer tips can be paid out without corrupting the cash drawer or
--      failing with INSUFFICIENT_FUNDS (and blocking currency deactivation with CURRENCY_HAS_MONEY).
--   2. Non-tip add_take_money rows (cash put in / taken out) remain strictly 'cash' — enforced by both
--      record_add_take_money (INVALID_VALUE) and add_take_money_method_check (DATABASE IS THE GATE RULE).
--   3. Cancelling a tip payout copies payment_method from the original (REVERSAL RULE) and restores only tips for
--      card/transfer payouts (leaving balance untouched), or both balance and tips for cash payouts.
--   4. Request-key idempotency covers payment_method, old 5-arg calls default to 'cash' (Going back), and
--      fn_reconcile_truth + make_monthly_snapshots match fn_business_summary_recompute.
-- Fails before 0444: paying a $5 card tip by transfer when USD drawer balance = 0 had no payment_method input and
-- failed with INSUFFICIENT_FUNDS, trapping tips and blocking update_currency(..., false) with CURRENCY_HAS_MONEY.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); open bill 5000; dish 5001 at 15,000 IQD.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;

SELECT symbol AS usd_symbol FROM public.currency WHERE id_business = 901 AND id = 5001 \gset
SELECT format($$SELECT public.update_currency(5001, 'USD', %L, false)$$, :'usd_symbol') AS usd_off \gset
SELECT format($$SELECT public.update_currency(5001, 'USD', %L, true)$$, :'usd_symbol') AS usd_on \gset
SELECT id AS owner_staff FROM public.staff WHERE id_business = 901 AND is_admin \gset

-- Add 3 prepared dishes (45,000 IQD ≈ $34.35) to open bill 5000 so USD payments + tips fit cleanly
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":3}]')$$,
  'TP01 setup: 3 dishes added to open bill 5000');

-- ── TP01: Card & transfer tips paid out by transfer / card with $0 cash drawer, then currency turned off ─────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 6, 5001, 'card', 0, NULL, 5)$$,
  'TP01 setup: $6 card payment + $5 tip');
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 4, 5001, 'transfer', 0, NULL, 3)$$,
  'TP01 setup: $4 transfer payment + $3 tip');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[0, 8]::numeric[], 'TP01 setup: USD cash drawer is $0, staff tips to hand out is $8');

-- Cash tip payout is still refused because there is $0 cash in the USD drawer
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -8, 5001, true, 'cash try', 'cash')$$,
  'INSUFFICIENT_FUNDS', 'TP01: cash tip payout refused when USD cash drawer has $0');

-- Transfer tip payout succeeds without touching the cash drawer
SELECT (atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -5, 5001, true, 'bank tips', 'transfer')$$) ->> 'id')::bigint AS tp_transfer \gset
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[0, 3]::numeric[], 'TP01: $5 transfer tip payout lowers tips to $3 and leaves drawer balance at $0');
SELECT is((SELECT payment_method::text || ':' || is_tip_payout::text FROM public.add_take_money WHERE id_business = 901 AND id = :tp_transfer),
  'transfer:true', 'TP01: transfer tip payout row stores payment_method = transfer');
SELECT is((SELECT details ->> 'method' FROM public.log WHERE id_business = 901 AND table_name = 'add_take_money' AND record_id = :tp_transfer),
  'transfer', 'TP01: audit log records method = transfer');

-- Card tip payout succeeds without touching the cash drawer
SELECT (atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -3, 5001, true, 'card tips', 'card')$$) ->> 'id')::bigint AS tp_card \gset
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[0, 0]::numeric[], 'TP01: $3 card tip payout clears tips to $0 with drawer balance still $0');

-- Currency can now be deactivated cleanly without faking a cash deposit!
SELECT atk.allowed(atk.owner(901), :'usd_off', 'TP01: USD deactivates cleanly once card/transfer tips are paid out');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_add_take_money(%s, 'while off', gen_random_uuid())$$, :tp_transfer),
  'CURRENCY_INACTIVE', 'TP01: cancelling a non-cash tip payout while USD is off raises CURRENCY_INACTIVE');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true, 'off', 'transfer')$$,
  'NOT_FOUND', 'TP01: non-cash tip payout in an inactive currency is refused with NOT_FOUND');
SELECT atk.allowed(atk.owner(901), :'usd_on', 'TP01 cleanup: USD turned back on');

-- ── TP02: Cancelling a non-cash tip payout copies payment_method and restores tips only (never phantom cash) ─────────
SELECT (atk.val(atk.owner(901), format($$SELECT public.cancel_add_take_money(%s, 'wrong staff', gen_random_uuid())$$, :tp_transfer)) ->> 'id')::bigint AS tp_transfer_rev \gset
SELECT is((SELECT payment_method::text || ':' || is_tip_payout::text || ':' || trim_scale(amount)::text
             FROM public.add_take_money WHERE id_business = 901 AND id = :tp_transfer_rev),
  'transfer:true:5', 'TP02: cancellation row copies payment_method = transfer and is_tip_payout = true');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[0, 5]::numeric[], 'TP02: cancelling transfer tip payout restores tips to $5 without adding cash to drawer');
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -5, 5001, true, 're-sent', 'transfer')$$,
  'TP02: tips paid out again by transfer');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[0, 0]::numeric[], 'TP02: USD drawer and tips back at 0');

-- ── TP03: Cash tip payout (and legacy 5-arg call) still moves both balance and tips ──────────────────────────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 10, 5001, 'cash', 0, NULL, 4)$$,
  'TP03 setup: $10 cash payment + $4 cash tip ($14 cash into drawer)');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[14, 4]::numeric[], 'TP03 setup: USD drawer has $14 cash and $4 tips');
-- 5-arg call omits p_payment_method -> defaults to 'cash' (Going back rule)
SELECT (atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -4, 5001, true, 'cash tips')$$) ->> 'id')::bigint AS tp_cash \gset
SELECT is((SELECT payment_method::text FROM public.add_take_money WHERE id_business = 901 AND id = :tp_cash),
  'cash', 'TP03: legacy 5-arg tip payout defaults payment_method to cash');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[10, 0]::numeric[], 'TP03: cash tip payout lowers both drawer balance ($14 -> $10) and tips ($4 -> $0)');
SELECT (atk.val(atk.owner(901), format($$SELECT public.cancel_add_take_money(%s, 'undo cash tip', gen_random_uuid())$$, :tp_cash)) ->> 'id')::bigint AS tp_cash_rev \gset
SELECT is((SELECT payment_method::text FROM public.add_take_money WHERE id_business = 901 AND id = :tp_cash_rev),
  'cash', 'TP03: cash tip cancellation keeps payment_method = cash');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[14, 4]::numeric[], 'TP03: cancelling cash tip payout restores both drawer ($14) and tips ($4)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -4, 5001, true, 'cash tips again', 'cash')$$,
  'TP03: explicit cash tip payout works');

-- ── TP04: Guards on RPC (TIPS_EXCEEDED, INVALID_VALUE, NO_PERMISSION, tenant isolation) ──────────────────────────────
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true, 'over', 'transfer')$$,
  'TIPS_EXCEEDED', 'TP04: transfer tip payout above tips refused with TIPS_EXCEEDED');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true, 'over', 'card')$$,
  'TIPS_EXCEEDED', 'TP04: card tip payout above tips refused with TIPS_EXCEEDED');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 5, 5001, true, 'pos tip', 'transfer')$$,
  'INVALID_VALUE', 'TP04: positive tip payout by transfer refused with INVALID_VALUE');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true, 'null m', NULL)$$,
  'INVALID_VALUE', 'TP04: NULL payment_method on tip payout refused with INVALID_VALUE');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 50, 5001, false, 'bad in', 'transfer')$$,
  'INVALID_VALUE', 'TP04: cash put-in with transfer refused with INVALID_VALUE');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -5, 5001, false, 'bad out', 'card')$$,
  'INVALID_VALUE', 'TP04: cash take-out with card refused with INVALID_VALUE');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 50, 5001, NULL, 'null tip', 'transfer')$$,
  'INVALID_VALUE', 'TP04: NULL is_tip_payout with transfer refused with INVALID_VALUE');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true, 'waiter', 'transfer')$$,
  'NO_PERMISSION', 'TP04: waiter without cash_drawer cannot record a transfer tip payout');
SELECT atk.refused(atk.owner(902), format($$SELECT public.cancel_add_take_money(%s, 'cross tenant', gen_random_uuid())$$, :tp_card),
  'NOT_FOUND', 'TP04: another business cannot cancel 901s card tip payout');

-- ── TP05: DATABASE IS THE GATE — direct table inserts bypassing record_add_take_money ────────────────────────────────
SELECT is(pg_temp.direct(format(
    $$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, payment_method)
      VALUES (901, 5001, 1310, %s, 10, 13100, false, 'transfer')$$, :owner_staff)),
  '23514', 'TP05: direct INSERT of non-tip transfer row refused by add_take_money_method_check');
SELECT is(pg_temp.direct(format(
    $$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, payment_method)
      VALUES (901, 5001, 1310, %s, -5, -6550, false, 'card')$$, :owner_staff)),
  '23514', 'TP05: direct INSERT of non-tip card row refused by add_take_money_method_check');
SELECT is(pg_temp.direct(format(
    $$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, payment_method)
      VALUES (901, 5001, 1310, %s, -1, -1310, true, NULL)$$, :owner_staff)),
  '23502', 'TP05: direct INSERT with NULL payment_method refused by NOT NULL');

-- ── TP06: Request-key idempotency and method fingerprint separation ──────────────────────────────────────────────────
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 11, 5001, 'card', 0, NULL, 10)$$,
  'TP06 setup: $11 card payment + $10 tip');
SELECT (atk.val(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000149', -4, 5001, true, 'batch 1', 'transfer')$$) ->> 'id')::bigint AS rk1 \gset
SELECT is((atk.val(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000149', -4, 5001, true, 'batch 1', 'transfer')$$) ->> 'id')::bigint,
  :rk1::bigint, 'TP06: retrying transfer tip payout with same key returns original id without double-deducting');
SELECT is((SELECT tips FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  6::numeric, 'TP06: tips lowered once ($10 -> $6)');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000149', -4, 5001, true, 'batch 1', 'card')$$,
  'REQUEST_KEY_REUSED', 'TP06: reusing transfer key with card raises REQUEST_KEY_REUSED');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000149', -4, 5001, true, 'batch 1', 'cash')$$,
  'REQUEST_KEY_REUSED', 'TP06: reusing transfer key with cash raises REQUEST_KEY_REUSED');
SELECT (atk.val(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000150', -2, 5001, true, 'batch 2', 'cash')$$) ->> 'id')::bigint AS rk2 \gset
SELECT is((atk.val(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000150', -2, 5001, true, 'batch 2')$$) ->> 'id')::bigint,
  :rk2::bigint, 'TP06: 5-arg retry matches explicit cash fingerprint');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money('f0000000-0000-4000-8000-000000000150', -2, 5001, true, 'batch 2', 'transfer')$$,
  'REQUEST_KEY_REUSED', 'TP06: reusing cash key with transfer raises REQUEST_KEY_REUSED');

-- ── TP07: Reconciliation (fn_reconcile_truth) and monthly snapshots agree with live balance and tips ─────────────────
-- USD state right now: cash drawer = $10 - $2 = $8, tips = $10 - $4 - $2 = $4
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001),
  array[8, 4]::numeric[], 'TP07: live USD summary is balance = $8, tips = $4');
SELECT is(atk.drift(), '', 'TP07: fn_reconcile_find sees zero drift across all cash/card/transfer tip moves');

-- Backdate 901 and its ledgers into the previous month inside this rolled-back test transaction, then snapshot
SET LOCAL session_replication_role = replica;
UPDATE public.business SET created_at = (date_trunc('month', now() AT TIME ZONE timezone) - interval '1 month')::timestamp AT TIME ZONE timezone
 WHERE id = 901;
UPDATE public.reservation_transaction
   SET created_at = (date_trunc('month', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)) - interval '2 days')::timestamp
                    AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)
 WHERE id_business = 901;
UPDATE public.add_take_money
   SET created_at = (date_trunc('month', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)) - interval '2 days')::timestamp
                    AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 901)
 WHERE id_business = 901;
SET LOCAL session_replication_role = origin;

SELECT ok(public.make_monthly_snapshots(901) > 0, 'TP07: make_monthly_snapshots created last month snapshot');
SELECT is((SELECT array[balance, tips] FROM public.monthly_business_summary_snapshot
            WHERE id_business = 901 AND id_currency = 5001 ORDER BY period_month DESC LIMIT 1),
  array[8, 4]::numeric[], 'TP07: monthly snapshot USD balance ($8) and tips ($4) exclude non-cash tip payouts from balance');

SELECT * FROM finish();
ROLLBACK;

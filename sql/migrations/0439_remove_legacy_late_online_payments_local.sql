-- 0439_remove_legacy_late_online_payments_local
--
-- RUNS ON: local
-- WHAT:    Clears any pre-0426 unapplied online_payment_taken / request_key entries (applied = false) so the
--          shop PC records them onto reservation_transaction (type = 'overpayment'), and drops the legacy
--          local function record_online_payment_given_back.
-- WHY:     Since 0424/0426 every reservation money movement lives on reservation_transaction (returned locally
--          via refund_overpayment), removing the legacy add_take_money / cloud-relay path (owner, 2026-12-27).
-- SAFE:    Only removes unapplied legacy cache entries (applied = false) and drops an unused local RPC.
-- MATCHES: sql/rpc/apply_online_payment.sql; sql/rpc/apply_online_debt_payment.sql; sql/INDEX.md; sql/RULES.md

DELETE FROM public.online_payment_taken
 WHERE COALESCE((result ->> 'applied')::boolean, false) = false;

DELETE FROM public.request_key
 WHERE function_name IN ('apply_online_payment', 'apply_online_debt_payment')
   AND COALESCE((result ->> 'applied')::boolean, false) = false;

DROP FUNCTION IF EXISTS public.record_online_payment_given_back(bigint, bigint, bigint, numeric, bigint, text, boolean);

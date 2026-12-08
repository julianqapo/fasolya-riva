-- 0247_recount_compares_numbers
--
-- RUNS ON: both
-- WHAT:    fn_reconcile_fix compares a closed bill's true total with its true paid amount as numbers, no longer as the
--          text they come out of JSON as. Nothing else in it changes.
-- WHY:     0 and 0.000 are the same number but not the same text. A bill whose every dish came back and whose money went
--          back is closed and balanced at 0, but its true total came out as '0' (no dish left) and its paid amount as
--          '0.000' (the payment and its refund). When its saved numbers were wrong, the nightly recount called it
--          unbalanced, logged a critical CLOSED_BILL_UNBALANCED and left the wrong numbers. Example: table 6 pays 15,000,
--          returns its burger and gets the 15,000 back; a trigger bug leaves its total at 15,000, and every night the
--          developer is told to look at a bill that adds up while the reports keep the wrong total.
-- SAFE:    Same inputs, same output. A closed bill that truly does not balance is still never changed and still named.
--          No table changes; no row is touched by the migration itself.
-- MATCHES: sql/rpc/fn_reconcile_fix.sql

-- rpc/fn_reconcile_fix.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_old jsonb; v_true jsonb; v_table text;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  PERFORM pg_catalog.set_config('app.reconcile', 'on', true);
  IF p_kind = 'batch' THEN
    PERFORM 1 FROM public.product WHERE id_business = p_id_business
      AND id = (SELECT id_product FROM public.product_finish WHERE id_business = p_id_business AND id = p_id) FOR UPDATE;
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product_finish x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product_finish', p_id);
      RETURN false;
    END IF;
    UPDATE public.product_finish SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product_finish';
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'product', p_id);
      RETURN false;
    END IF;
    UPDATE public.product SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'product';
  ELSIF p_kind = 'bill' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'profit', x.profit, 'final_total', x.final_total, 'final_profit', x.final_profit, 'paid', x.paid) INTO v_old FROM public.reservation x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    -- as numbers (0247): as text a bill balanced at 0 was '0' (no dish left) against '0.000' (a payment and its refund)
    IF (SELECT is_discharged FROM public.reservation WHERE id_business = p_id_business AND id = p_id)
       AND (v_true ->> 'final_total')::numeric <> (v_true ->> 'paid')::numeric THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'reservation', p_id);
      RETURN false;
    END IF;
    UPDATE public.reservation SET total = (v_true ->> 'total')::numeric, profit = (v_true ->> 'profit')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_profit = (v_true ->> 'final_profit')::numeric, paid = (v_true ->> 'paid')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'reservation';
  ELSIF p_kind = 'invoice' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'total_base', x.total_base, 'final_total', x.final_total, 'final_total_base', x.final_total_base, 'amount_paid', x.amount_paid, 'amount_paid_base', x.amount_paid_base) INTO v_old FROM public.invoice x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'invoice', p_id);
      RETURN false;
    END IF;
    UPDATE public.invoice SET total = (v_true ->> 'total')::numeric, total_base = (v_true ->> 'total_base')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_total_base = (v_true ->> 'final_total_base')::numeric, amount_paid = (v_true ->> 'amount_paid')::numeric, amount_paid_base = (v_true ->> 'amount_paid_base')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'invoice';
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object('total_due', x.total_due, 'total_due_base', x.total_due_base) INTO v_old FROM public.business_supplier_summary x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_supplier_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_supplier_summary SET total_due = (v_true ->> 'total_due')::numeric, total_due_base = (v_true ->> 'total_due_base')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_supplier_summary';
  ELSIF p_kind = 'summary' THEN
    SELECT pg_catalog.jsonb_build_object('balance', x.balance, 'tips', x.tips, 'debt', x.debt, 'customer_debt', x.customer_debt) INTO v_old FROM public.business_summary x WHERE x.id_business = p_id_business AND x.id_currency = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_summary', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_summary SET balance = (v_true ->> 'balance')::numeric, tips = (v_true ->> 'tips')::numeric, debt = (v_true ->> 'debt')::numeric, customer_debt = (v_true ->> 'customer_debt')::numeric WHERE id_business = p_id_business AND id_currency = p_id;
    v_table := 'business_summary';
  ELSIF p_kind = 'customer' THEN
    SELECT pg_catalog.jsonb_build_object('debt', x.debt) INTO v_old FROM public.business_customer x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NULL OR v_old = v_true THEN RETURN false; END IF;
    IF false THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'business_customer', p_id);
      RETURN false;
    END IF;
    UPDATE public.business_customer SET debt = (v_true ->> 'debt')::numeric WHERE id_business = p_id_business AND id = p_id;
    v_table := 'business_customer';
  ELSE
    RETURN false;
  END IF;
  PERFORM public.fn_log(p_id_business, v_table, p_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'new_value', v_true), NULL, NULL);
  PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CACHE_CORRECTED', pg_catalog.format('%s %s corrected by the nightly recount', v_table, p_id),
    pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'warning', v_table, p_id);
  RETURN true;
END
$$;
ALTER FUNCTION public.fn_reconcile_fix(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_fix(bigint, text, bigint) FROM PUBLIC;

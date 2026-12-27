-- fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   RECOUNT UNDER LOCK RULE: fixes ONE cached row in its own short transaction: takes the business lock, locks the row,
--            recounts it again, and writes only if the stored value still differs, with a Log row (the system) and a
--            system_error_log row. A closed bill whose true numbers would not balance is never changed: a critical alert
--            names it instead; its total and paid amount are compared as numbers (0247). Sets app.reconcile for its own
--            transaction, so the true drawer may be below 0. A batch fixed counts its product's total again in the same
--            transaction (0347), so a sale never sees one without the other.
-- INPUTS:    the business, the kind, the row (or currency) id
-- OUTPUT:    true if it corrected the row
-- TABLES:    the cached table of that kind (update; a batch: its product too), log, system_error_log
-- LOCKS:     the business lock, then the row FOR UPDATE (a batch: its product first, then the batch)
-- CHECKS:    the row still differs after the recount under the lock
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal, never granted. SET search_path = ''. Granted to fasolya_local_server (the local server's job runner).
-- ERRORS:    none of its own

CREATE FUNCTION public.fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_old jsonb; v_true jsonb; v_table text; v_prod bigint; v_had numeric; v_sum numeric;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  PERFORM pg_catalog.set_config('app.reconcile', 'on', true);
  IF p_kind = 'batch' THEN
    SELECT id, item_left INTO v_prod, v_had FROM public.product WHERE id_business = p_id_business
      AND id = (SELECT id_product FROM public.product_finish WHERE id_business = p_id_business AND id = p_id) FOR UPDATE;
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product_finish x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.product_finish SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
      -- its product's total is counted again in the same step, never moved by the batch's change (0347): a product already right
      -- went below 0 (10 stored, 2 true, the product at 2: 2 - 8) and the whole fix failed until the next hour
      SELECT COALESCE(SUM(item_left), 0) INTO v_sum FROM public.product_finish WHERE id_business = p_id_business AND id_product = v_prod;
      IF v_sum <> v_had THEN
        UPDATE public.product SET item_left = v_sum WHERE id_business = p_id_business AND id = v_prod;
        PERFORM public.fn_log(p_id_business, 'product', v_prod, 'update', pg_catalog.jsonb_build_object(
          'old_value', pg_catalog.jsonb_build_object('item_left', v_had), 'new_value', pg_catalog.jsonb_build_object('item_left', v_sum)), NULL, NULL);
      END IF;
      v_table := 'product_finish';
    END IF;
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', x.item_left) INTO v_old FROM public.product x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.product SET item_left = (v_true ->> 'item_left')::numeric WHERE id_business = p_id_business AND id = p_id;
      v_table := 'product';
    END IF;
  ELSIF p_kind = 'bill' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'profit', x.profit, 'final_total', x.final_total, 'final_profit', x.final_profit, 'paid', x.paid) INTO v_old FROM public.reservation x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      -- as numbers (0247): as text a bill balanced at 0 was '0' (no dish left) against '0.000' (a payment and its refund)
      IF (SELECT is_discharged FROM public.reservation WHERE id_business = p_id_business AND id = p_id)
         AND (v_true ->> 'final_total')::numeric <> (v_true ->> 'paid')::numeric THEN
        PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
          pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'reservation', p_id);
      ELSE
        UPDATE public.reservation SET total = (v_true ->> 'total')::numeric, profit = (v_true ->> 'profit')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_profit = (v_true ->> 'final_profit')::numeric, paid = (v_true ->> 'paid')::numeric WHERE id_business = p_id_business AND id = p_id;
        v_table := 'reservation';
      END IF;
    END IF;
  ELSIF p_kind = 'invoice' THEN
    SELECT pg_catalog.jsonb_build_object('total', x.total, 'total_base', x.total_base, 'final_total', x.final_total, 'final_total_base', x.final_total_base, 'amount_paid', x.amount_paid, 'amount_paid_base', x.amount_paid_base) INTO v_old FROM public.invoice x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.invoice SET total = (v_true ->> 'total')::numeric, total_base = (v_true ->> 'total_base')::numeric, final_total = (v_true ->> 'final_total')::numeric, final_total_base = (v_true ->> 'final_total_base')::numeric, amount_paid = (v_true ->> 'amount_paid')::numeric, amount_paid_base = (v_true ->> 'amount_paid_base')::numeric WHERE id_business = p_id_business AND id = p_id;
      v_table := 'invoice';
    END IF;
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object('total_due', x.total_due, 'total_due_base', x.total_due_base) INTO v_old FROM public.business_supplier_summary x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.business_supplier_summary SET total_due = (v_true ->> 'total_due')::numeric, total_due_base = (v_true ->> 'total_due_base')::numeric WHERE id_business = p_id_business AND id = p_id;
      v_table := 'business_supplier_summary';
    END IF;
  ELSIF p_kind = 'summary' THEN
    SELECT pg_catalog.jsonb_build_object('balance', x.balance, 'tips', x.tips, 'debt', x.debt, 'customer_debt', x.customer_debt) INTO v_old FROM public.business_summary x WHERE x.id_business = p_id_business AND x.id_currency = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.business_summary SET balance = (v_true ->> 'balance')::numeric, tips = (v_true ->> 'tips')::numeric, debt = (v_true ->> 'debt')::numeric, customer_debt = (v_true ->> 'customer_debt')::numeric WHERE id_business = p_id_business AND id_currency = p_id;
      v_table := 'business_summary';
    END IF;
  ELSIF p_kind = 'customer' THEN
    SELECT pg_catalog.jsonb_build_object('debt', x.debt) INTO v_old FROM public.business_customer x WHERE x.id_business = p_id_business AND x.id = p_id FOR UPDATE;
    v_true := public.fn_reconcile_truth(p_id_business, p_kind, p_id);
    IF v_old IS NOT NULL AND v_old <> v_true THEN
      UPDATE public.business_customer SET debt = (v_true ->> 'debt')::numeric WHERE id_business = p_id_business AND id = p_id;
      v_table := 'business_customer';
    END IF;
  END IF;
  -- always reset app.reconcile before returning so trigger guards stay active for the rest of the transaction (0434)
  PERFORM pg_catalog.set_config('app.reconcile', '', true);
  IF v_table IS NULL THEN RETURN false; END IF;
  PERFORM public.fn_log(p_id_business, v_table, p_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'new_value', v_true), NULL, NULL);
  PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CACHE_CORRECTED', pg_catalog.format('%s %s corrected by the nightly recount', v_table, p_id),
    pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'warning', v_table, p_id);
  RETURN true;
END
$$;
ALTER FUNCTION public.fn_reconcile_fix(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_fix(bigint, text, bigint) FROM PUBLIC;

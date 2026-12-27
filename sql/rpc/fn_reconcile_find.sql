-- fn_reconcile_find(p_id_business bigint, p_kind text) RETURNS TABLE (id bigint)
--
-- RUNS ON:   both
-- PURPOSE:   FULL RECOUNT RULE: lists EVERY row of one kind of a business whose stored cache differs from its true count (the
--            whole history, never only what changed today). It only finds rows; each fix is fn_reconcile_fix.
-- INPUTS:    the business, the kind
-- OUTPUT:    the ids (for 'summary': the currencies) that may be wrong
-- TABLES:    every cached table of that kind and its sources (read)
-- LOCKS:     none (a read)
-- CHECKS:    none
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal (called by run_daily_jobs as the database owner; never granted). SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_reconcile_find(p_id_business bigint, p_kind text)
RETURNS TABLE (id bigint)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT x.id FROM (
    SELECT pf.id, pg_catalog.jsonb_build_object('item_left', pf.item_left) AS stored FROM public.product_finish pf WHERE p_kind = 'batch' AND pf.id_business = p_id_business
    UNION ALL SELECT p.id, pg_catalog.jsonb_build_object('item_left', p.item_left) FROM public.product p WHERE p_kind = 'product' AND p.id_business = p_id_business
    UNION ALL SELECT r.id, pg_catalog.jsonb_build_object('total', r.total, 'profit', r.profit, 'final_total', r.final_total, 'final_profit', r.final_profit, 'paid', r.paid)
      FROM public.reservation r WHERE p_kind = 'bill' AND r.id_business = p_id_business
    UNION ALL SELECT i.id, pg_catalog.jsonb_build_object('total', i.total, 'total_base', i.total_base, 'final_total', i.final_total,
      'final_total_base', i.final_total_base, 'amount_paid', i.amount_paid, 'amount_paid_base', i.amount_paid_base)
      FROM public.invoice i WHERE p_kind = 'invoice' AND i.id_business = p_id_business
    UNION ALL SELECT s.id, pg_catalog.jsonb_build_object('total_due', s.total_due, 'total_due_base', s.total_due_base)
      FROM public.business_supplier_summary s WHERE p_kind = 'supplier_summary' AND s.id_business = p_id_business
    UNION ALL SELECT b.id_currency, pg_catalog.jsonb_build_object('balance', b.balance, 'tips', b.tips, 'debt', b.debt, 'customer_debt', b.customer_debt)
      FROM public.business_summary b WHERE p_kind = 'summary' AND b.id_business = p_id_business
    UNION ALL SELECT c.id, pg_catalog.jsonb_build_object('debt', c.debt) FROM public.business_customer c WHERE p_kind = 'customer' AND c.id_business = p_id_business
  ) x
  WHERE x.stored <> public.fn_reconcile_truth(p_id_business, p_kind, x.id)
$$;
ALTER FUNCTION public.fn_reconcile_find(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_find(bigint, text) FROM PUBLIC;

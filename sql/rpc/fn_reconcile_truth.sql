-- fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The true values of one cached row, counted from its source rows exactly as its triggers add them (0 with
--            nothing): kinds batch, product, bill, invoice, supplier_summary, summary (id =
--            the currency), customer (business_customer). The ONE place each recount formula is written (FULL RECOUNT RULE).
-- INPUTS:    the business, the kind, the row (or currency) id
-- OUTPUT:    the true values as {column: value}
-- TABLES:    the source tables of that kind (read)
-- LOCKS:     none (a read; fn_reconcile_fix calls it again under the locks)
-- CHECKS:    none
-- CALLED BY: fn_reconcile_fix, fn_reconcile_find
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    none

CREATE FUNCTION public.fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v jsonb; v_tot bigint; v_cost bigint; dsc public.reservation_discount%ROWTYPE; idsc public.invoice_discount%ROWTYPE;
  i public.invoice%ROWTYPE; v_fin bigint; v_paid bigint; v_idec integer; v_bdec integer; v_base bigint; v_cur bigint;
BEGIN
  IF p_kind = 'batch' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', pf.quantity - COALESCE((SELECT SUM(m.quantity) FROM public.product_finish_movement m
             WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id), 0)) INTO v
      FROM public.product_finish pf WHERE pf.id_business = p_id_business AND pf.id = p_id;
  ELSIF p_kind = 'product' THEN
    SELECT pg_catalog.jsonb_build_object('item_left', COALESCE((SELECT SUM(pf.item_left) FROM public.product_finish pf
             WHERE pf.id_business = p.id_business AND pf.id_product = p.id), 0)) INTO v
      FROM public.product p WHERE p.id_business = p_id_business AND p.id = p_id;
  ELSIF p_kind = 'bill' THEN
    SELECT COALESCE(SUM(pg_catalog.round(quantity * price_sell)), 0)::bigint, COALESCE(SUM(pg_catalog.round(quantity * price_buy)), 0)::bigint
      INTO v_tot, v_cost FROM public.reservation_order WHERE id_business = p_id_business AND id_reservation = p_id AND NOT is_deleted;
    SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = p_id_business AND id_reservation = p_id;
    v_fin := public.discount_applied(v_tot, dsc.type, dsc.value);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'profit', v_tot - v_cost, 'final_total', v_fin, 'final_profit', v_fin - v_cost,
      'paid', COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                         AND id_reservation = p_id AND type IN ('payment', 'refund', 'write_off', 'debt')), 0));
  ELSIF p_kind = 'invoice' THEN
    SELECT * INTO i FROM public.invoice WHERE id_business = p_id_business AND id = p_id;
    SELECT * INTO idsc FROM public.invoice_discount WHERE id_business = p_id_business AND id_invoice = p_id;
    SELECT ci.decimal_places, cb.decimal_places INTO v_idec, v_bdec FROM public.currency ci
      JOIN public.currency cb ON cb.id_business = ci.id_business AND cb.is_base WHERE ci.id_business = p_id_business AND ci.id = i.id_currency;
    -- BATCH TOTAL RULE: each batch at its total_cost; its returns as one rounding of the net units
    -- (a reversal counts negative), the same figure fn_invoice_apply_stock keeps. total_base stays
    -- each movement's own ROUND(units × cost_base).
    SELECT COALESCE(SUM(pf.total_cost), 0)::bigint - COALESCE(SUM(r.ret), 0)::bigint,
           COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost_base)), 0)::bigint - COALESCE(SUM(r.ret_base), 0)::bigint
      INTO v_tot, v_cost
      FROM public.product_finish pf
      LEFT JOIN LATERAL (SELECT pg_catalog.round(COALESCE(SUM(m.quantity), 0) * pf.total_cost / pf.quantity)::bigint ret,
                                COALESCE(SUM(pg_catalog.round(m.quantity * pf.cost_base)), 0)::bigint ret_base
                           FROM public.product_finish_movement m WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id
                            AND m.type = 'returned_to_supplier') r ON true
     WHERE pf.id_business = p_id_business AND pf.id_invoice = p_id;
    v_fin := public.discount_applied(v_tot, idsc.type, idsc.value);
    v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_invoice = p_id), 0);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'total_base', v_cost, 'final_total', v_fin,
      'final_total_base', public.fn_to_base(v_fin, i.exchange_rate, v_idec, v_bdec), 'amount_paid', v_paid,
      'amount_paid_base', public.fn_to_base(v_paid, i.exchange_rate, v_idec, v_bdec));
  ELSIF p_kind = 'supplier_summary' THEN
    SELECT pg_catalog.jsonb_build_object(
      'total_due', COALESCE((SELECT SUM(final_total - amount_paid) FROM public.invoice iv WHERE iv.id_business = s.id_business
                              AND iv.id_supplier = s.id_supplier AND iv.id_currency = s.id_currency), 0),
      'total_due_base', COALESCE((SELECT SUM(final_total_base - amount_paid_base) FROM public.invoice iv WHERE iv.id_business = s.id_business
                              AND iv.id_supplier = s.id_supplier AND iv.id_currency = s.id_currency), 0)) INTO v
      FROM public.business_supplier_summary s WHERE s.id_business = p_id_business AND s.id = p_id;
  ELSIF p_kind = 'summary' THEN
    v_cur := p_id;
    SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
    v := pg_catalog.jsonb_build_object(
      'balance', COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = v_cur
                             AND type IN ('payment', 'refund', 'debt_payment', 'tip') AND payment_method = 'cash'), 0)
               + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = v_cur), 0)
               - COALESCE((SELECT SUM(amount) FROM public.expenditure WHERE id_business = p_id_business AND id_currency = v_cur AND payment_method = 'cash'), 0)
               - COALESCE((SELECT SUM(amount) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_currency = v_cur
                             AND type IN ('payment', 'refund') AND payment_method = 'cash'), 0),
      'tips', COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = v_cur AND type = 'tip'), 0)
            + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = v_cur AND is_tip_payout), 0),
      'debt', COALESCE((SELECT SUM(total_due) FROM public.business_supplier_summary WHERE id_business = p_id_business AND id_currency = v_cur), 0),
      'customer_debt', CASE WHEN v_cur = v_base THEN COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
            FROM public.reservation_transaction WHERE id_business = p_id_business AND type IN ('debt', 'debt_payment', 'debt_write_off')), 0) ELSE 0 END);
  ELSIF p_kind = 'customer' THEN
    v := pg_catalog.jsonb_build_object('debt', COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
           FROM public.reservation_transaction WHERE id_business = p_id_business AND id_business_customer = p_id
            AND type IN ('debt', 'debt_payment', 'debt_write_off')), 0));
  END IF;
  RETURN v;
END
$$;
ALTER FUNCTION public.fn_reconcile_truth(bigint, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reconcile_truth(bigint, text, bigint) FROM PUBLIC;

-- 0090_return_share_of_the_net
--
-- RUNS ON: both
-- WHAT:    BATCH TOTAL RULE. A return to the supplier no longer comes off the invoice as
--          ROUND(that movement's units × total_cost ÷ quantity). It comes off as the change in
--          ROUND(net units returned × total_cost ÷ quantity), where the net is every return of that
--          batch so far and a reversal counts negative. correct_batch redoes that one figure at the
--          new total. The nightly recount (fn_reconcile_truth) uses the same figure. The stock cost
--          (total_base) is unchanged: each movement's ROUND(units × cost_base).
-- WHY:     rounding each return on its own does not add up to the paper total, and can go past it.
--          Example: 100 napkins bought for 50, returned one at a time. Each ROUND(0.5) is 1, so 100
--          came off a total of 50 and the invoice went to −50: the supplier appeared to owe 50.
--          One rounding of the net is 50 when all 100 are back, and the invoice is 0. Three returns
--          of 1 from a batch of 3 bought for 10 now take off 10, not 9.
-- MATCHES: sql/triggers/fn_invoice_apply_stock.sql, sql/rpc/fn_reconcile_truth.sql,
--          sql/tables/invoice.sql, sql/tables/product_finish.sql, sql/RULES.md BATCH TOTAL RULE

-- triggers/fn_invoice_apply_stock.sql
CREATE OR REPLACE FUNCTION public.fn_invoice_apply_stock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_biz bigint; v_inv bigint; d_total bigint := 0; d_base bigint := 0;
  b public.product_finish%ROWTYPE; v_net numeric; v_old_base bigint; v_new_base bigint;
BEGIN
  IF TG_TABLE_NAME = 'product_finish_movement' THEN                      -- B: a return
    SELECT * INTO b FROM public.product_finish WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
    IF b.id_invoice IS NULL THEN RETURN NULL; END IF;
    -- net includes this movement (AFTER INSERT). The invoice moves by the change in the one rounded share.
    SELECT COALESCE(SUM(quantity), 0) INTO v_net FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id_product_finish AND type = 'returned_to_supplier';
    d_total := -(pg_catalog.round(v_net * b.total_cost / b.quantity)::bigint
               - pg_catalog.round((v_net - NEW.quantity) * b.total_cost / b.quantity)::bigint);
    d_base  := -pg_catalog.round(NEW.quantity * b.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := b.id_invoice;
  ELSIF TG_OP = 'INSERT' THEN                                             -- A: batch saved
    d_total := NEW.total_cost;
    d_base  := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  ELSIF TG_OP = 'DELETE' THEN                                             -- A: batch deleted
    d_total := -OLD.total_cost;
    d_base  := -pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint;
    v_biz := OLD.id_business; v_inv := OLD.id_invoice;
  ELSE                                                                    -- C: corrected batch
    SELECT COALESCE(SUM(quantity), 0),
           COALESCE(SUM(pg_catalog.round(quantity * OLD.cost_base)), 0)::bigint,
           COALESCE(SUM(pg_catalog.round(quantity * NEW.cost_base)), 0)::bigint
      INTO v_net, v_old_base, v_new_base FROM public.product_finish_movement
     WHERE id_business = NEW.id_business AND id_product_finish = NEW.id AND type = 'returned_to_supplier';
    d_total := NEW.total_cost - OLD.total_cost
             + pg_catalog.round(v_net * OLD.total_cost / OLD.quantity)::bigint
             - pg_catalog.round(v_net * NEW.total_cost / NEW.quantity)::bigint;
    d_base := pg_catalog.round(NEW.quantity * NEW.cost_base)::bigint
            - pg_catalog.round(OLD.quantity * OLD.cost_base)::bigint
            + v_old_base - v_new_base;
    v_biz := NEW.id_business; v_inv := NEW.id_invoice;
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = v_biz AND id = v_inv FOR UPDATE;
  UPDATE public.invoice SET total = total + d_total, total_base = total_base + d_base
   WHERE id_business = v_biz AND id = v_inv;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_invoice_apply_stock() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_invoice_apply_stock() FROM PUBLIC;


-- rpc/fn_reconcile_truth.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint)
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

-- 0444_tip_payout_payment_method
--
-- RUNS ON: both
-- WHAT:    Adds payment_method (public.payment_method NOT NULL DEFAULT 'cash') and table constraint
--          add_take_money_method_check (CHECK (payment_method = 'cash' OR is_tip_payout) NOT VALID) to
--          add_take_money. Updates fn_add_take_money_reverse to copy payment_method on cancellations,
--          fn_business_summary_recompute / fn_reconcile_truth / make_monthly_snapshots to count only
--          payment_method = 'cash' rows in business_summary.balance (keeping all is_tip_payout rows in
--          business_summary.tips), and record_add_take_money to accept p_payment_method (last, DEFAULT 'cash').
-- WHY:     Tips collected on card or transfer payments raise business_summary.tips without adding cash to
--          business_summary.balance. Previously add_take_money had no payment_method and every tip payout
--          always subtracted from the cash drawer (business_summary.balance), so paying out card/transfer tips
--          by bank transfer or card either drained the physical cash drawer or failed with INSUFFICIENT_FUNDS
--          when drawer cash was lower than tips (also permanently blocking currency deactivation with
--          CURRENCY_HAS_MONEY). Now cash in/out remains strictly cash (enforced by both the RPC and table
--          constraint), while tip payouts can be recorded as cash, card, or transfer: cash lowers both balance
--          and tips; card and transfer lower tips only.
-- SAFE:    ADD COLUMN ... NOT NULL DEFAULT 'cash' is instant in Postgres and backfills existing rows as 'cash';
--          older shop PCs pushing add_take_money payloads without payment_method inherit 'cash' via the default.
--          The new CHECK uses NOT VALID (SAFE CONSTRAINT RULE). record_add_take_money keeps its existing 5
--          inputs in order and adds p_payment_method last with DEFAULT 'cash' (Going back); the request-key
--          fingerprint includes 'm' only when p_payment_method IS DISTINCT FROM 'cash', matching pre-0444 retries.
-- MATCHES: sql/tables/add_take_money.sql, sql/tables/business_summary.sql,
--          sql/triggers/fn_add_take_money_reverse.sql, sql/triggers/fn_business_summary_recompute.sql,
--          sql/rpc/record_add_take_money.sql, sql/rpc/cancel_add_take_money.sql,
--          sql/rpc/fn_reconcile_truth.sql, sql/rpc/make_monthly_snapshots.sql;
--          sql/RULES.md PAYMENT METHOD RULE, TIP RULE, REVERSAL RULE, FULL RECOUNT RULE

ALTER TABLE public.add_take_money
  ADD COLUMN payment_method public.payment_method NOT NULL DEFAULT 'cash';

ALTER TABLE public.add_take_money
  ADD CONSTRAINT add_take_money_method_check
  CHECK (payment_method = 'cash' OR is_tip_payout) NOT VALID;

-- triggers/fn_add_take_money_reverse.sql
CREATE OR REPLACE FUNCTION public.fn_add_take_money_reverse()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.add_take_money%ROWTYPE;
BEGIN
  SELECT * INTO o FROM public.add_take_money WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', NEW.id_reversed_transaction), 'add_take_money', NEW.id_reversed_transaction);
  END IF;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', pg_catalog.format('row %s is itself a cancellation', o.id), 'add_take_money', o.id);
  END IF;
  NEW.id_currency := o.id_currency; NEW.exchange_rate := o.exchange_rate; NEW.id_staff := o.id_staff;
  NEW.is_tip_payout := o.is_tip_payout; NEW.payment_method := o.payment_method;
  NEW.amount := -o.amount; NEW.amount_in_base_currency := -o.amount_in_base_currency;
  RETURN NEW;
END
$$;

-- triggers/fn_business_summary_recompute.sql
CREATE OR REPLACE FUNCTION public.fn_business_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d_balance numeric := 0; d_tips numeric := 0; d_debt numeric := 0; d_cdebt numeric := 0;
BEGIN
  IF TG_TABLE_NAME = 'business_supplier_summary' THEN
    d_debt := NEW.total_due - OLD.total_due;
  ELSIF TG_TABLE_NAME = 'reservation_transaction' THEN
    IF NEW.type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
    IF NEW.type = 'tip' THEN d_tips := NEW.amount; END IF;
    IF NEW.type = 'debt' THEN d_cdebt := NEW.amount_in_base_currency;
    ELSIF NEW.type IN ('debt_payment', 'debt_write_off') THEN d_cdebt := -NEW.amount_in_base_currency; END IF;
  ELSIF TG_TABLE_NAME = 'invoice_transaction' THEN
    IF NEW.type IN ('payment', 'refund') AND NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'add_take_money' THEN
    IF NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
    IF NEW.is_tip_payout THEN d_tips := NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'expenditure' THEN
    IF NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  END IF;
  IF d_balance <> 0 OR d_tips <> 0 OR d_debt <> 0 THEN
    UPDATE public.business_summary SET balance = balance + d_balance, tips = tips + d_tips, debt = debt + d_debt
     WHERE id_business = NEW.id_business AND id_currency = NEW.id_currency;
  END IF;
  IF d_cdebt <> 0 THEN
    UPDATE public.business_summary bs SET customer_debt = bs.customer_debt + d_cdebt
      FROM public.currency c
     WHERE bs.id_business = NEW.id_business AND c.id_business = bs.id_business AND c.id = bs.id_currency AND c.is_base;
  END IF;
  RETURN NULL;
END
$$;

-- rpc/fn_reconcile_truth.sql
CREATE OR REPLACE FUNCTION public.fn_reconcile_truth(p_id_business bigint, p_kind text, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v jsonb; v_tot numeric; v_cost numeric; dsc public.reservation_discount%ROWTYPE; idsc public.invoice_discount%ROWTYPE;
  i public.invoice%ROWTYPE; v_fin numeric; v_paid numeric; v_base numeric; v_cur bigint;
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
    SELECT COALESCE(SUM(pg_catalog.round(quantity * price_sell, 3)), 0), COALESCE(SUM(pg_catalog.round(quantity * price_buy, 3)), 0)
      INTO v_tot, v_cost FROM public.reservation_order WHERE id_business = p_id_business AND id_reservation = p_id AND NOT is_deleted;
    SELECT * INTO dsc FROM public.reservation_discount WHERE id_business = p_id_business AND id_reservation = p_id;
    v_fin := public.discount_applied(v_tot, dsc.type, dsc.value);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'profit', v_tot - v_cost, 'final_total', v_fin, 'final_profit', v_fin - v_cost,
      'paid', COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                         AND id_reservation = p_id AND type IN ('payment', 'refund', 'write_off', 'debt')), 0));
  ELSIF p_kind = 'invoice' THEN
    SELECT * INTO i FROM public.invoice WHERE id_business = p_id_business AND id = p_id;
    SELECT * INTO idsc FROM public.invoice_discount WHERE id_business = p_id_business AND id_invoice = p_id;
    -- BATCH TOTAL RULE: each batch at its total_cost; its returns as one rounding of the net units
    -- (a reversal counts negative), the same figure fn_invoice_apply_stock keeps. total_base stays
    -- each movement's own ROUND(units × cost_base).
    SELECT COALESCE(SUM(pf.total_cost), 0) - COALESCE(SUM(r.ret), 0),
           COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost_base, 3)), 0) - COALESCE(SUM(r.ret_base), 0)
      INTO v_tot, v_cost
      FROM public.product_finish pf
      LEFT JOIN LATERAL (SELECT pg_catalog.round(COALESCE(SUM(m.quantity), 0) * pf.total_cost / pf.quantity, 3) ret,
                                COALESCE(SUM(pg_catalog.round(m.quantity * pf.cost_base, 3)), 0) ret_base
                           FROM public.product_finish_movement m WHERE m.id_business = pf.id_business AND m.id_product_finish = pf.id
                            AND m.type = 'returned_to_supplier') r ON true
     WHERE pf.id_business = p_id_business AND pf.id_invoice = p_id;
    v_fin := public.discount_applied(v_tot, idsc.type, idsc.value);
    v_paid := COALESCE((SELECT SUM(amount_in_invoice_currency) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_invoice = p_id), 0);
    v := pg_catalog.jsonb_build_object('total', v_tot, 'total_base', v_cost, 'final_total', v_fin,
      'final_total_base', public.fn_to_base(v_fin, i.exchange_rate), 'amount_paid', v_paid,
      'amount_paid_base', public.fn_to_base(v_paid, i.exchange_rate));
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
                             AND type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND payment_method = 'cash'), 0)
               + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = v_cur AND payment_method = 'cash'), 0)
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

-- rpc/make_monthly_snapshots.sql
CREATE OR REPLACE FUNCTION public.make_monthly_snapshots(p_id_business bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE b public.business%ROWTYPE; v_month date; v_end timestamptz; c record; v_base bigint; v_n integer := 0;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT * INTO b FROM public.business WHERE id = p_id_business;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  v_month := pg_catalog.date_trunc('month', b.created_at AT TIME ZONE b.timezone)::date;
  WHILE v_month < pg_catalog.date_trunc('month', pg_catalog.now() AT TIME ZONE b.timezone)::date LOOP
    v_end := ((v_month + interval '1 month')::timestamp AT TIME ZONE b.timezone);
    FOR c IN SELECT id FROM public.currency WHERE id_business = p_id_business LOOP
      IF NOT EXISTS (SELECT 1 FROM public.monthly_business_summary_snapshot WHERE id_business = p_id_business AND id_currency = c.id AND period_month = v_month) THEN
        INSERT INTO public.monthly_business_summary_snapshot (id_business, id_currency, balance, debt, customer_debt, tips, period_month)
        VALUES (p_id_business, c.id,
          COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = c.id AND created_at < v_end
                     AND type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND payment_method = 'cash'), 0)
          + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = c.id AND payment_method = 'cash' AND created_at < v_end), 0)
          - COALESCE((SELECT SUM(amount) FROM public.expenditure WHERE id_business = p_id_business AND id_currency = c.id AND payment_method = 'cash' AND created_at < v_end), 0)
          - COALESCE((SELECT SUM(amount) FROM public.invoice_transaction WHERE id_business = p_id_business AND id_currency = c.id
                       AND type IN ('payment', 'refund') AND payment_method = 'cash' AND created_at < v_end), 0),
          COALESCE((SELECT SUM(i.final_total) FROM public.invoice i WHERE i.id_business = p_id_business AND i.id_currency = c.id AND i.created_at < v_end), 0)
          - COALESCE((SELECT SUM(t.amount_in_invoice_currency) FROM public.invoice_transaction t JOIN public.invoice i ON i.id_business = t.id_business
                       AND i.id = t.id_invoice WHERE t.id_business = p_id_business AND i.id_currency = c.id AND t.created_at < v_end), 0),
          CASE WHEN c.id = v_base THEN COALESCE((SELECT SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency ELSE -amount_in_base_currency END)
            FROM public.reservation_transaction WHERE id_business = p_id_business AND type IN ('debt', 'debt_payment', 'debt_write_off') AND created_at < v_end), 0) ELSE 0 END,
          COALESCE((SELECT SUM(amount) FROM public.reservation_transaction WHERE id_business = p_id_business AND id_currency = c.id AND type = 'tip' AND created_at < v_end), 0)
          + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = c.id AND is_tip_payout AND created_at < v_end), 0),
          v_month);
        v_n := v_n + 1;
      END IF;
    END LOOP;
    v_month := (v_month + interval '1 month')::date;
  END LOOP;
  RETURN v_n;
END
$$;

-- rpc/record_add_take_money.sql
DROP FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text);

CREATE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL, p_payment_method public.payment_method DEFAULT 'cash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  -- method joins the fingerprint only when not 'cash', so an in-flight retry from before 0444 keeps its fingerprint
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money',
    pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout)
    || CASE WHEN p_payment_method IS DISTINCT FROM 'cash' THEN pg_catalog.jsonb_build_object('m', p_payment_method) ELSE '{}'::jsonb END);
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'add_take_money', NULL);

  IF p_amount IS NULL OR p_amount = 0 OR (COALESCE(p_is_tip_payout, false) AND p_amount > 0)
     OR p_payment_method IS NULL OR (NOT COALESCE(p_is_tip_payout, false) AND p_payment_method <> 'cash') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an amount that is not 0; handing out tips takes money out; cash in or out is always cash', 'add_take_money', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, payment_method, note)
  VALUES (l.o_id_business, p_id_currency, 1, l.o_id_staff, p_amount, 0, COALESCE(p_is_tip_payout, false), p_payment_method, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object(
    'amount', p_amount, 'id_currency', p_id_currency, 'is_tip_payout', p_is_tip_payout, 'method', p_payment_method), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) TO authenticated;

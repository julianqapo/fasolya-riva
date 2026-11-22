-- 0024_nightly_jobs
--
-- RUNS ON: both
-- WHAT:    The nightly safety net: fn_reconcile_truth (each recount formula, once), fn_reconcile_find (every row that
--          may be wrong), fn_reconcile_fix (one row, under the business lock), make_monthly_snapshots,
--          cleanup_request_keys, and the hourly procedure run_daily_jobs that runs them per business (MISSED NIGHT RULE).
-- WHY:     FULL RECOUNT RULE and RECOUNT UNDER LOCK RULE: a trigger bug must never leave a wrong number for good, and a
--          fix must never overwrite a sale saved during the count.
-- MATCHES: sql/rpc/fn_reconcile_truth.sql, fn_reconcile_find.sql, fn_reconcile_fix.sql, make_monthly_snapshots.sql,
--          cleanup_request_keys.sql, run_daily_jobs.sql

-- rpc/fn_reconcile_truth.sql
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
    SELECT COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost)), 0)::bigint - COALESCE(SUM(r.ret), 0)::bigint,
           COALESCE(SUM(pg_catalog.round(pf.quantity * pf.cost_base)), 0)::bigint - COALESCE(SUM(r.ret_base), 0)::bigint
      INTO v_tot, v_cost
      FROM public.product_finish pf
      LEFT JOIN LATERAL (SELECT SUM(pg_catalog.round(m.quantity * pf.cost)) ret, SUM(pg_catalog.round(m.quantity * pf.cost_base)) ret_base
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

-- rpc/fn_reconcile_find.sql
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

-- rpc/fn_reconcile_fix.sql
CREATE FUNCTION public.fn_reconcile_fix(p_id_business bigint, p_kind text, p_id bigint)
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
    IF (SELECT is_discharged FROM public.reservation WHERE id_business = p_id_business AND id = p_id) AND (v_true ->> 'final_total') <> (v_true ->> 'paid') THEN
      PERFORM public.log_system_error(p_id_business, 'reconciliation', 'CLOSED_BILL_UNBALANCED', 'a closed bill would not balance with its true numbers; a person must look',
        pg_catalog.jsonb_build_object('stored', v_old, 'true', v_true), 'critical', 'reservation', p_id);
      RETURN false;
    END IF;
    UPDATE public.reservation SET total = (v_true ->> 'total')::bigint, profit = (v_true ->> 'profit')::bigint, final_total = (v_true ->> 'final_total')::bigint, final_profit = (v_true ->> 'final_profit')::bigint, paid = (v_true ->> 'paid')::bigint WHERE id_business = p_id_business AND id = p_id;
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
    UPDATE public.invoice SET total = (v_true ->> 'total')::bigint, total_base = (v_true ->> 'total_base')::bigint, final_total = (v_true ->> 'final_total')::bigint, final_total_base = (v_true ->> 'final_total_base')::bigint, amount_paid = (v_true ->> 'amount_paid')::bigint, amount_paid_base = (v_true ->> 'amount_paid_base')::bigint WHERE id_business = p_id_business AND id = p_id;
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
    UPDATE public.business_supplier_summary SET total_due = (v_true ->> 'total_due')::bigint, total_due_base = (v_true ->> 'total_due_base')::bigint WHERE id_business = p_id_business AND id = p_id;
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
    UPDATE public.business_summary SET balance = (v_true ->> 'balance')::bigint, tips = (v_true ->> 'tips')::bigint, debt = (v_true ->> 'debt')::bigint, customer_debt = (v_true ->> 'customer_debt')::bigint WHERE id_business = p_id_business AND id_currency = p_id;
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
    UPDATE public.business_customer SET debt = (v_true ->> 'debt')::bigint WHERE id_business = p_id_business AND id = p_id;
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

-- rpc/make_monthly_snapshots.sql
CREATE FUNCTION public.make_monthly_snapshots(p_id_business bigint)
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
                     AND type IN ('payment', 'refund', 'debt_payment', 'tip') AND payment_method = 'cash'), 0)
          + COALESCE((SELECT SUM(amount) FROM public.add_take_money WHERE id_business = p_id_business AND id_currency = c.id AND created_at < v_end), 0)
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
ALTER FUNCTION public.make_monthly_snapshots(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.make_monthly_snapshots(bigint) FROM PUBLIC;

-- rpc/cleanup_request_keys.sql
CREATE FUNCTION public.cleanup_request_keys()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.request_key WHERE created_at < pg_catalog.now() - interval '2 days';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_request_keys() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_request_keys() FROM PUBLIC;

-- rpc/run_daily_jobs.sql
CREATE PROCEDURE public.run_daily_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; v_last date; v_yesterday date; k text; r record;
BEGIN
  FOR b IN SELECT id FROM public.business
            WHERE closed_at IS NULL
              AND (CASE pg_catalog.current_setting('app.origin', true) WHEN 'local' THEN sync_type = 'hybrid' ELSE sync_type = 'cloud' END)
            ORDER BY id LOOP
    v_yesterday := public.fn_business_today(b.id) - 1;
    INSERT INTO public.daily_job_run (id_business, last_day) VALUES (b.id, v_yesterday - 1) ON CONFLICT (id_business) DO NOTHING;
    COMMIT;
    SELECT last_day INTO v_last FROM public.daily_job_run WHERE id_business = b.id FOR UPDATE SKIP LOCKED;
    IF v_last IS NULL OR v_last >= v_yesterday THEN
      COMMIT;
      CONTINUE;
    END IF;
    -- FULL RECOUNT RULE, in RUN ORDER; each fix commits on its own (RECOUNT UNDER LOCK RULE)
    FOREACH k IN ARRAY ARRAY['batch', 'product', 'bill', 'invoice', 'supplier_summary', 'customer', 'summary'] LOOP
      FOR r IN SELECT id FROM public.fn_reconcile_find(b.id, k) LOOP
        PERFORM public.fn_reconcile_fix(b.id, k, r.id);
        COMMIT;
      END LOOP;
    END LOOP;
    PERFORM public.make_monthly_snapshots(b.id);
    UPDATE public.daily_job_run SET last_day = v_yesterday, updated_at = pg_catalog.now() WHERE id_business = b.id;
    COMMIT;
  END LOOP;
  PERFORM public.cleanup_request_keys();
  COMMIT;
END
$$;
ALTER PROCEDURE public.run_daily_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_daily_jobs() FROM PUBLIC;

-- the local server's job runner runs these on its own database (the cloud runs them through pg_cron as the owner)
GRANT EXECUTE ON FUNCTION public.fn_reconcile_find(bigint, text), public.fn_reconcile_fix(bigint, text, bigint),
  public.make_monthly_snapshots(bigint), public.cleanup_request_keys() TO fasolya_local_server;
GRANT EXECUTE ON PROCEDURE public.run_daily_jobs() TO fasolya_local_server;

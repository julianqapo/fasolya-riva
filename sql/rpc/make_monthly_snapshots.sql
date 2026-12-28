-- make_monthly_snapshots(p_id_business bigint) RETURNS integer
--
-- RUNS ON:   both
-- PURPOSE:   Makes every finished month's snapshot that is missing, since the business was created (Periodic Data Snapshots,
--            MISSED NIGHT RULE), from the ledger rows created before local midnight on the 1st. A month that has its rows is
--            never made again (Locked Periods).
-- INPUTS:    the business
-- OUTPUT:    how many snapshot rows were made
-- TABLES:    the four ledgers, invoices (read), monthly_business_summary_snapshot (insert)
-- LOCKS:     the business lock
-- CHECKS:    none
-- CALLED BY: run_daily_jobs
-- ACCESS:    internal (called by run_daily_jobs as the database owner; never granted). SET search_path = ''.
-- ERRORS:    none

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
ALTER FUNCTION public.make_monthly_snapshots(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.make_monthly_snapshots(bigint) FROM PUBLIC;

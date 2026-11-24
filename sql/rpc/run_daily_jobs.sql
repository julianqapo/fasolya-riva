-- run_daily_jobs() — a PROCEDURE
--
-- RUNS ON:   both
-- PURPOSE:   The hourly job (MISSED NIGHT RULE): for each business whose source of truth is this server (local:
--            hybrid businesses; cloud: cloud-mode businesses), not closed, and whose last checked day is before
--            yesterday (its own time zone): the full recount (FULL RECOUNT RULE, in RUN ORDER: batches, products,
--            bills, invoices, supplier summaries, customer debts, drawers), each fix in its own transaction, then the
--            missing monthly snapshots, then last_day = yesterday. Then old request keys and old wrong-login rows
--            (LOGIN TRY LIMIT RULE) are deleted. A run that fails
--            keeps last_day and is tried again next hour.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    daily_job_run (insert, lock, update), and those of fn_reconcile_find / fn_reconcile_fix /
--            make_monthly_snapshots / cleanup_request_keys / cleanup_login_attempts
-- LOCKS:     the business's daily_job_run row FOR UPDATE SKIP LOCKED (a second runner skips the business); each fix
--            takes the business lock and its row lock in its own short transaction
-- CHECKS:    none
-- CALLED BY: pg_cron every hour (cloud, as the database owner); the local server's job runner every hour.
-- ACCESS:    a PROCEDURE with COMMIT between steps, so it is not SECURITY DEFINER; run by the database owner or
--            fasolya_local_server, never granted to logins. The job runner logs a failed run (error_source 'cron_job').
-- ERRORS:    none of its own.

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
  PERFORM public.cleanup_login_attempts();
  COMMIT;
END
$$;
ALTER PROCEDURE public.run_daily_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_daily_jobs() FROM PUBLIC;

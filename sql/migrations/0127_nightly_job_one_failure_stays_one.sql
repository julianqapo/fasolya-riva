-- 0127_nightly_job_one_failure_stays_one
--
-- RUNS ON: both
-- WHAT:    run_daily_jobs catches a failure per step and per business: it is undone, logged as a critical 'cron_job'
--          row for that business, and the job goes on with the next fix and the next business. A business with a
--          failure keeps last_day and gets no snapshot (tried again next hour). On the local server a business that is
--          switching to cloud or was replaced is skipped.
-- WHY:     The job runs every business one after another. One error at one business (Riva) stopped the whole run, so
--          every business after her (Adam's café) got no recount, no monthly snapshot and no cleanup, every hour, and
--          nothing was logged (MISSED NIGHT RULE says only that business waits, and the failure is logged).
-- SAFE:    Replaces one procedure; no table changes.
-- MATCHES: sql/rpc/run_daily_jobs.sql

-- sql/rpc/run_daily_jobs.sql
CREATE OR REPLACE PROCEDURE public.run_daily_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; v_last date; v_yesterday date; k text; v_id bigint; v_ids bigint[]; v_ok boolean; v_step text; v_d text;
BEGIN
  FOR b IN SELECT id FROM public.business
            WHERE closed_at IS NULL
              AND (CASE pg_catalog.current_setting('app.origin', true) WHEN 'local' THEN sync_type = 'hybrid' ELSE sync_type = 'cloud' END)
              -- local: a business switching to cloud or replaced takes no writes (SYNC BARRIER); skipped, not failed
              AND (pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
                   OR NOT EXISTS (SELECT 1 FROM public.business_sync s
                                   WHERE s.id_business = business.id AND (s.is_lockdown_mode OR s.is_replaced)))
            ORDER BY id LOOP
    v_ok := true;
    v_step := 'start';
    -- ONE FAILURE STAYS ONE: each step has its own handler, and every COMMIT sits outside them (a COMMIT inside a
    -- block with a handler is not allowed)
    BEGIN
      v_yesterday := public.fn_business_today(b.id) - 1;
      INSERT INTO public.daily_job_run (id_business, last_day) VALUES (b.id, v_yesterday - 1) ON CONFLICT (id_business) DO NOTHING;
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
      PERFORM public.log_system_error(b.id, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
        SQLERRM, pg_catalog.jsonb_build_object('step', v_step), 'critical');
      v_ok := false;
    END;
    COMMIT;
    IF NOT v_ok THEN CONTINUE; END IF;
    SELECT last_day INTO v_last FROM public.daily_job_run WHERE id_business = b.id FOR UPDATE SKIP LOCKED;
    IF v_last IS NULL OR v_last >= v_yesterday THEN
      COMMIT;
      CONTINUE;
    END IF;
    -- FULL RECOUNT RULE, in RUN ORDER; each fix commits on its own (RECOUNT UNDER LOCK RULE)
    FOREACH k IN ARRAY ARRAY['batch', 'product', 'bill', 'invoice', 'supplier_summary', 'customer', 'summary'] LOOP
      v_ids := NULL;
      BEGIN
        v_step := 'find ' || k;
        SELECT pg_catalog.array_agg(id) INTO v_ids FROM public.fn_reconcile_find(b.id, k);
      EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
        PERFORM public.log_system_error(b.id, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
          SQLERRM, pg_catalog.jsonb_build_object('step', v_step), 'critical');
        v_ok := false;
      END;
      FOREACH v_id IN ARRAY COALESCE(v_ids, '{}') LOOP
        BEGIN
          v_step := 'fix ' || k;
          PERFORM public.fn_reconcile_fix(b.id, k, v_id);
        EXCEPTION WHEN OTHERS THEN
          GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
          PERFORM public.log_system_error(b.id, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
            SQLERRM, pg_catalog.jsonb_build_object('step', v_step), 'critical', k, v_id);
          v_ok := false;
        END;
        COMMIT;
      END LOOP;
    END LOOP;
    -- a business with a failed fix gets no snapshot (it would freeze a wrong total) and keeps last_day: retried next hour
    IF v_ok THEN
      BEGIN
        v_step := 'snapshot';
        PERFORM public.make_monthly_snapshots(b.id);
        UPDATE public.daily_job_run SET last_day = v_yesterday, updated_at = pg_catalog.now() WHERE id_business = b.id;
      EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
        PERFORM public.log_system_error(b.id, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
          SQLERRM, pg_catalog.jsonb_build_object('step', v_step), 'critical');
      END;
    END IF;
    COMMIT;
  END LOOP;
  BEGIN
    PERFORM public.cleanup_request_keys();
    PERFORM public.cleanup_login_attempts();
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
    PERFORM public.log_system_error(0, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
      SQLERRM, pg_catalog.jsonb_build_object('step', 'cleanup'), 'critical');
  END;
  COMMIT;
END
$$;
ALTER PROCEDURE public.run_daily_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_daily_jobs() FROM PUBLIC;

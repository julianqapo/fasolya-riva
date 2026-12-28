-- 0445_daily_job_clock_back.sql
-- RUNS ON: both
--
-- WHAT:    run_daily_jobs clamps a future daily_job_run.last_day (v_last > v_yesterday) back to v_yesterday - 1
--          before deciding whether to skip the business. No table, input or grant changes.
-- WHY:     A shop PC that ran run_daily_jobs while its clock was ahead of real time stamped daily_job_run.last_day
--          in the future. Once the clock was corrected back to real time (e.g. w32tm /resync), IF v_last >= v_yesterday
--          silently skipped every nightly recount and monthly snapshot until real time caught up to that future date.
--          0406 clamped sync_queue and business_sync future timestamps, and hourly.ts now waits for a verified clock,
--          but clamping daily_job_run.last_day here ensures any already-stamped future date self-heals immediately.
-- SAFE:    Replaces run_daily_jobs with the same signature and grants. Normal past/current last_day values are untouched.
-- MATCHES: sql/rpc/run_daily_jobs.sql; sql/RULES.md MISSED NIGHT RULE

-- rpc/run_daily_jobs.sql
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
    -- PRINTED BY 7 AM (0201): every hour, not once a night, so it is done soon after 7:00 in the business's own time; a
    -- failure is logged and the recount still runs
    BEGIN
      v_step := 'printed by 7 am';
      PERFORM public.fn_mark_closed_bills_printed(b.id);
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_d = PG_EXCEPTION_DETAIL;
      PERFORM public.log_system_error(b.id, 'cron_job', COALESCE(CASE WHEN v_d LIKE '{%' THEN v_d::jsonb ->> 'code' END, SQLSTATE),
        SQLERRM, pg_catalog.jsonb_build_object('step', v_step), 'critical');
    END;
    COMMIT;
    SELECT last_day INTO v_last FROM public.daily_job_run WHERE id_business = b.id FOR UPDATE SKIP LOCKED;
    -- backward clock correction (0445): a last_day left in the future (from a shop PC that booted ahead of real time
    -- before its clock was corrected) must not skip nightly recounts and monthly snapshots until real time catches up
    IF v_last > v_yesterday THEN
      UPDATE public.daily_job_run SET last_day = v_yesterday - 1, updated_at = pg_catalog.now() WHERE id_business = b.id;
      v_last := v_yesterday - 1;
    END IF;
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

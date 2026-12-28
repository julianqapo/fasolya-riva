-- run_daily_jobs() — a PROCEDURE
--
-- RUNS ON:   both
-- PURPOSE:   The hourly job (MISSED NIGHT RULE): for each business whose source of truth is this server (local:
--            hybrid businesses; cloud: cloud-mode businesses), not closed, and whose last checked day is before
--            yesterday (its own time zone): the full recount (FULL RECOUNT RULE, in RUN ORDER: batches, products,
--            bills, invoices, supplier summaries, customer debts, drawers), each fix in its own transaction, then the
--            missing monthly snapshots, then last_day = yesterday. Every hour, for each such business, the lines of bills
--            closed before 7:00 this morning are marked printed (PRINTED BY 7 AM, fn_mark_closed_bills_printed, 0201).
--            Then old request keys and old wrong-login rows
--            (LOGIN TRY LIMIT RULE) are deleted. ONE FAILURE STAYS ONE (0127): a step that fails for one business
--            (a fix, a find, the snapshot) is undone, logged as a critical 'cron_job' row for that business, and the
--            job goes on with that business's other fixes and then the next business; a business with a failure keeps
--            last_day and gets no snapshot, so it is tried again next hour. A last_day left in the future (a shop PC that
--            ran ahead of real time before its clock was corrected, 0445) is clamped back to v_yesterday - 1 so recounts
--            and monthly snapshots never stall until real time catches up. On the local server a business that is
--            switching to cloud or was replaced is skipped (its writes are refused, SYNC BARRIER); the cloud runs it
--            once the switch ends.
--            Why: the businesses run one after another in one job; without this, one error at Riva stopped the job,
--            and Adam's café after her got no recount, no snapshot and no cleanup, every hour, with nothing logged.
-- INPUTS:    none
-- OUTPUT:    none
-- TABLES:    daily_job_run (insert, lock, update), business_sync (read, local), system_error_log (through
--            log_system_error), and those of fn_mark_closed_bills_printed / fn_reconcile_find / fn_reconcile_fix /
--            make_monthly_snapshots / cleanup_request_keys / cleanup_login_attempts
-- LOCKS:     the business's daily_job_run row FOR UPDATE SKIP LOCKED (a second runner skips the business); each fix
--            takes the business lock and its row lock in its own short transaction
-- CHECKS:    none
-- CALLED BY: pg_cron every hour (cloud, as the database owner); the local server's hourly job (shop-pc/server/src/database/hourly.ts), as the owner.
-- ACCESS:    a PROCEDURE with COMMIT between steps, so it cannot be SECURITY DEFINER: it runs only as the database owner
--            (cloud: pg_cron; local: the server program's hourly job, with the owner login it already uses to install and
--            update the database). Never granted to logins or to fasolya_local_server (0128: as that role it was refused,
--            since the role writes no table itself). It logs its own failures (error_source 'cron_job').
-- ERRORS:    none of its own; it raises nothing, every failure is logged instead.

CREATE PROCEDURE public.run_daily_jobs()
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

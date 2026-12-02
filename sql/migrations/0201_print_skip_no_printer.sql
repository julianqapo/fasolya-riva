-- 0201_print_skip_no_printer
--
-- RUNS ON: both
-- WHAT:    (1) fn_print_jobs lists only the lines whose menu section prints on a printer. (2) fn_mark_closed_bills_printed,
--          run by run_daily_jobs every hour: the lines still not printed on bills closed before 7:00 this morning (the
--          business's own time) are marked printed (PRINT TICKET RULE, PRINTED BY 7 AM, owner 2026-12-02).
-- WHY:     (1) A line whose section has no printer was never printed, so it stayed "not printed" for good; the print list is
--          the 20 oldest bills with such lines, so once 20 bills held one, nothing new ever printed. Example: Riva's cold
--          drinks have no printer; after 20 tables with a Pepsi, table 21's grill never reached the kitchen, while every
--          printer worked. (2) A closed bill's ticket must never print later. Example: a café works three months on the
--          cloud, then gives its kitchen a printer; it would have printed three months of old orders first. At 7 am and not
--          at closing, because a takeaway paid at the counter is cooked after it is paid, and its ticket must still print
--          once a printer out of paper is refilled.
-- SAFE:    Function bodies only, and the marking changes only is_printed (read by printing alone). Nothing is refused that
--          was allowed before.
-- MATCHES: sql/rpc/fn_print_jobs.sql, sql/rpc/fn_mark_closed_bills_printed.sql, sql/rpc/run_daily_jobs.sql

-- rpc/fn_print_jobs.sql
CREATE OR REPLACE FUNCTION public.fn_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH bills AS (
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS first_at
      FROM public.reservation_order o
     WHERE o.id_business = p_id_business AND NOT o.is_printed AND o.parent_order_id IS NULL
       AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)
     GROUP BY o.id_reservation ORDER BY 2 LIMIT 20
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', r.id, 'place', pl.number, 'order_type', r.order_type,
    'lines', (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'product', p.name, 'quantity', o.quantity, 'note', o.note,
                'customer_number', o.customer_number, 'waiter', st.username, 'cancelled', o.is_deleted, 'created_at', o.created_at,
                'gift_place', (SELECT gp.number FROM public.reservation gr JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
                                WHERE gr.id_business = o.id_business AND gr.id = o.id_reservation_gift_receiver),
                'printers', COALESCE((SELECT pg_catalog.jsonb_agg(mp.printer_name ORDER BY mp.printer_name) FROM public.menu_printer mp
                                       WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu), '[]'::jsonb)) ORDER BY o.id)
                FROM public.reservation_order o
                JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
                LEFT JOIN public.staff st ON st.id_business = o.id_business AND st.id = o.id_staff
               WHERE o.id_business = p_id_business AND o.id_reservation = r.id AND NOT o.is_printed AND o.parent_order_id IS NULL
                 AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)))
    ORDER BY b.first_at, r.id), '[]'::jsonb)
    FROM bills b
    JOIN public.reservation r ON r.id_business = p_id_business AND r.id = b.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
$$;
ALTER FUNCTION public.fn_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_print_jobs(bigint) FROM PUBLIC;

-- rpc/fn_mark_closed_bills_printed.sql
CREATE FUNCTION public.fn_mark_closed_bills_printed(p_id_business bigint)
RETURNS integer
LANGUAGE sql
SET search_path = ''
AS $$
  WITH cut AS (
    -- the latest 7:00 that has passed, in the business's time zone
    SELECT (pg_catalog.date_trunc('day', (pg_catalog.now() AT TIME ZONE b.timezone) - interval '7 hours') + interval '7 hours')
             AT TIME ZONE b.timezone AS at
      FROM public.business b WHERE b.id = p_id_business
  ), done AS (
    UPDATE public.reservation_order o SET is_printed = true, updated_at = pg_catalog.now()
      FROM public.reservation r, cut
     WHERE o.id_business = p_id_business AND NOT o.is_printed
       AND r.id_business = o.id_business AND r.id = o.id_reservation AND r.is_discharged AND r.discharged_at < cut.at
    RETURNING o.id
  )
  SELECT pg_catalog.count(*)::integer FROM done
$$;
ALTER FUNCTION public.fn_mark_closed_bills_printed(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mark_closed_bills_printed(bigint) FROM PUBLIC;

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

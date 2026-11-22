-- 0045_waiting_orders_expire
--
-- RUNS ON: cloud
-- WHAT:    expire_waiting_orders(): an app order staff have not answered within 30 minutes becomes 'expired'. And the
--          cloud's jobs are scheduled with pg_cron, where it can be installed (Supabase): expire_waiting_orders every
--          minute, run_daily_jobs and run_cloud_hourly_jobs every hour. A database without pg_cron (a test database)
--          skips the schedule.
-- WHY:     WAITING ORDER TIMEOUT RULE (owner, 2026-11-22). Example: Riva's shop loses its internet at lunch; customers
--          keep ordering from the app and see "Waiting" for two hours; now each order expires after 30 minutes and the
--          customer is told. The schedule was never in a migration: on the dev project no cloud job ran at all, so
--          the nightly recount and the hourly erase of deleted customers' delivery data never happened (SQL FIRST RULE).
-- MATCHES: sql/rpc/expire_waiting_orders.sql; sql/RULES.md WAITING ORDER TIMEOUT RULE; run_daily_jobs.sql and
--          run_cloud_hourly_jobs.sql (CALLED BY)

CREATE FUNCTION public.expire_waiting_orders()
RETURNS integer
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE b bigint; v_n integer; v_all integer := 0;
BEGIN
  FOR b IN SELECT DISTINCT id_business FROM public.reservation_order_pending
            WHERE status = 'pending' AND NOT is_gift_wish AND created_at < pg_catalog.now() - interval '30 minutes' ORDER BY 1 LOOP
    UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
     WHERE id_business = b AND status = 'pending' AND NOT is_gift_wish AND created_at < pg_catalog.now() - interval '30 minutes';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_all := v_all + v_n;
  END LOOP;
  RETURN v_all;
END
$$;
ALTER FUNCTION public.expire_waiting_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.expire_waiting_orders() FROM PUBLIC;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_available_extensions WHERE name = 'pg_cron') THEN
    CREATE EXTENSION IF NOT EXISTS pg_cron;
    PERFORM cron.schedule('fasolya-expire-waiting-orders', '* * * * *', 'SELECT public.expire_waiting_orders()');
    PERFORM cron.schedule('fasolya-daily-jobs', '5 * * * *', 'CALL public.run_daily_jobs()');
    PERFORM cron.schedule('fasolya-cloud-hourly-jobs', '35 * * * *', 'CALL public.run_cloud_hourly_jobs()');
  END IF;
END $$;

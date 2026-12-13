-- 0297_switch_waits_for_cleanup
--
-- RUNS ON: cloud
-- WHAT:    fn_move_cloud_counters waits up to 2 seconds for each synced table (was half a second), and a deadlock while it
--          waits is SWITCH_BUSY too.
-- WHY:     Found by the development database's test runs (2026-12-13): "Move back to the cloud" and "Go back to the cloud"
--          failed with SWITCH_BUSY. Postgres's own cleanup (autovacuum) holds a lock this step waits for, and Postgres stops
--          the cleanup only after a lock has waited deadlock_timeout (1 s); with half a second the step always gave up first.
--          Example: the cleanup ran on most synced tables every minute, so Riva's move back failed again and again.
-- SAFE:    One replaced internal function with the same input; no table changes.
-- MATCHES: sql/rpc/fn_move_cloud_counters.sql

CREATE OR REPLACE FUNCTION public.fn_move_cloud_counters(p_id_business bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE t record; v_seq text; v_max bigint; v_last bigint; v_moved integer := 0;
BEGIN
  -- above deadlock_timeout (1 s): Postgres then stops its own cleanup (autovacuum) for this lock instead of this step
  -- giving up; a save of another business is never cancelled, since a deadlock cancels the waiter, this step (0297)
  PERFORM pg_catalog.set_config('lock_timeout', '2s', true);
  FOR t IN SELECT c.relname FROM pg_catalog.pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
              AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg WHERE tg.tgrelid = c.oid AND tg.tgname = 'trg_' || c.relname || '_mirror_guard')
            ORDER BY c.relname LOOP
    v_seq := pg_catalog.pg_get_serial_sequence('public.' || pg_catalog.quote_ident(t.relname), 'id');
    CONTINUE WHEN v_seq IS NULL;
    BEGIN
      EXECUTE pg_catalog.format('LOCK TABLE public.%I IN EXCLUSIVE MODE', t.relname);
    EXCEPTION WHEN lock_not_available OR deadlock_detected THEN
      PERFORM public.fn_raise('SWITCH_BUSY', pg_catalog.format('table %s is busy; try the step again', t.relname), 'business', p_id_business);
    END;
    EXECUTE pg_catalog.format('SELECT pg_catalog.max(id) FROM public.%I WHERE id_business = $1', t.relname) INTO v_max USING p_id_business;
    EXECUTE pg_catalog.format('SELECT last_value FROM %s', v_seq) INTO v_last;
    IF v_max > v_last THEN
      PERFORM pg_catalog.setval(v_seq, v_max);
      v_moved := v_moved + 1;
    END IF;
  END LOOP;
  RETURN v_moved;
END
$$;
ALTER FUNCTION public.fn_move_cloud_counters(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_move_cloud_counters(bigint) FROM PUBLIC;

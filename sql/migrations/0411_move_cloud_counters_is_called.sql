-- 0411_move_cloud_counters_is_called
--
-- RUNS ON: cloud
-- WHAT:    fn_move_cloud_counters reads both last_value and is_called from each synced table's id sequence and calls
--          setval(v_seq, v_max, true) when v_max > v_last OR (v_max = v_last AND NOT v_called).
-- WHY:     A brand-new Postgres bigserial sequence starts at last_value = 1, is_called = false (the next insert gets 1).
--          When a hybrid shop PC created the first row of a synced table (id 1) and synced it to the cloud, the cloud's
--          sequence stayed at (1, false). On switching back to the cloud, IF v_max > v_last (1 > 1) was false, so
--          setval was skipped and the very next cloud insert got id 1 and failed with duplicate key (23505).
-- SAFE:    CREATE OR REPLACE on an internal cloud function only; sequences still only ever move forward.
-- MATCHES: sql/rpc/fn_move_cloud_counters.sql, sql/RULES.md
-- TESTS:   sql_test/attack/29_switch_counters.sql

CREATE OR REPLACE FUNCTION public.fn_move_cloud_counters(p_id_business bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE t record; v_seq text; v_max bigint; v_last bigint; v_called boolean; v_moved integer := 0;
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
    EXECUTE pg_catalog.format('SELECT last_value, is_called FROM %s', v_seq) INTO v_last, v_called;
    -- 0411: an unused sequence (is_called = false) hands out last_value on the next insert; mark it used when v_max = v_last
    IF v_max > v_last OR (v_max = v_last AND NOT v_called) THEN
      PERFORM pg_catalog.setval(v_seq, v_max, true);
      v_moved := v_moved + 1;
    END IF;
  END LOOP;
  RETURN v_moved;
END
$$;
ALTER FUNCTION public.fn_move_cloud_counters(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_move_cloud_counters(bigint) FROM PUBLIC;

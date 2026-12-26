-- fn_move_cloud_counters(p_id_business bigint) RETURNS integer
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYNC BARRIER step 4a and GO BACK TO CLOUD (0142): before the cloud becomes a business's writer again, every
--            id counter of a synced table is moved past that business's highest id, so the cloud never hands it a number
--            its local server already used. A counter only ever moves forward. Also advances when the counter's
--            last_value equals the business's highest id while is_called is false (e.g. a fresh sequence at 1, unused,
--            after a shop PC pushed id 1: 0411), so the next cloud insert never collides with that id (23505).
--            Why: on the cloud each table has ONE counter that every business shares; the local server numbered this
--            business's rows with its own counter, which is usually further on. Example: Riva's shop PC reached order line
--            50,000 while the shared cloud counter was at 20,000; after the switch back her waiter's next line got 20,001,
--            which she already had, and every save failed until the counter passed 50,000.
-- INPUTS:    the business (from the caller's login, never from an app)
-- OUTPUT:    how many counters moved
-- TABLES:    every synced table (the ones with a mirror guard trigger, WHERE EACH TABLE EXISTS group 1): lock, read; their
--            id sequences (read, setval)
-- LOCKS:     each synced table IN EXCLUSIVE MODE, in name order, until the caller's transaction ends (a few milliseconds:
--            another business's save on that table waits that long). Why: the counter is read, then set; without the lock
--            another business could take numbers in between and setval would move the counter back below them. A table
--            busy for more than 2 seconds fails the step (lock_timeout) and the caller simply tries again.
--            Why 2 seconds, above deadlock_timeout (1 s; 0297): Postgres's own cleanup (autovacuum) holds a lock this one
--            waits for, and Postgres stops the cleanup only after a lock has waited deadlock_timeout. With half a second the
--            step gave up first, every time the cleanup was on a table. Example: on the development database the cleanup ran
--            on most synced tables every minute, and "Move back to the cloud" failed with SWITCH_BUSY again and again. If a
--            real deadlock forms, Postgres cancels the one that waited, this step, never another business's save.
-- CHECKS:    none (a counter already past the business's ids is left alone)
-- CALLED BY: switch_step('finish_to_cloud'), go_back_to_cloud
-- ACCESS:    internal, never granted. SECURITY DEFINER (owner fasolya_api: it locks the tables and sets their sequences),
--            SET search_path = ''.
-- ERRORS:    SWITCH_BUSY (a table stayed busy for 2 seconds, or the wait ran into a deadlock: try the step again).

CREATE FUNCTION public.fn_move_cloud_counters(p_id_business bigint)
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

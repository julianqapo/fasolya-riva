-- 0142_move_cloud_counters
--
-- RUNS ON: cloud
-- WHAT:    New fn_move_cloud_counters: moves every synced table's id counter past one business's highest id, each table
--          locked for a moment. switch_step('finish_to_cloud') and go_back_to_cloud call it before the cloud becomes the
--          business's writer again (SYNC BARRIER step 4a, GO BACK TO CLOUD).
-- WHY:     Found by the database audit (2026-11-27). On the cloud each table has one counter shared by every business; a
--          hybrid business's local server numbered its rows with its own counter, usually further on. Example: Riva's shop
--          PC reached order line 50,000 while the cloud counter was at 20,000; after she switched back to the cloud, her
--          waiter's next line got 20,001, which she already had, and every save failed until the counter passed 50,000.
--          SYNC BARRIER step 4 always said the counters move; no function did it, and the local server cannot on the cloud.
-- SAFE:    A new internal function and two replaced functions with the same inputs; no table changes.
-- MATCHES: sql/rpc/fn_move_cloud_counters.sql, sql/rpc/switch_step.sql, sql/rpc/go_back_to_cloud.sql

-- sql/rpc/fn_move_cloud_counters.sql
CREATE FUNCTION public.fn_move_cloud_counters(p_id_business bigint)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE t record; v_seq text; v_max bigint; v_last bigint; v_moved integer := 0;
BEGIN
  -- below deadlock_timeout (1 s): if another business's save holds a table, this step gives up first, never that save
  PERFORM pg_catalog.set_config('lock_timeout', '500ms', true);
  FOR t IN SELECT c.relname FROM pg_catalog.pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
              AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg WHERE tg.tgrelid = c.oid AND tg.tgname = 'trg_' || c.relname || '_mirror_guard')
            ORDER BY c.relname LOOP
    v_seq := pg_catalog.pg_get_serial_sequence('public.' || pg_catalog.quote_ident(t.relname), 'id');
    CONTINUE WHEN v_seq IS NULL;
    BEGIN
      EXECUTE pg_catalog.format('LOCK TABLE public.%I IN EXCLUSIVE MODE', t.relname);
    EXCEPTION WHEN lock_not_available THEN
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

-- sql/rpc/switch_step.sql
CREATE OR REPLACE FUNCTION public.switch_step(p_step text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_req text;
BEGIN
  SELECT switch_requested_to INTO v_req FROM public.business_sync WHERE id_business = v_biz;
  IF p_step = 'freeze_for_hybrid' AND v_req = 'hybrid' THEN
    UPDATE public.business SET sync_type = 'hybrid' WHERE id = v_biz;
    UPDATE public.business_sync SET last_applied_queue_id = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  -- step 3 only after step 2 froze the cloud (sync_type is already 'hybrid'): never two places taking writes at once
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' AND (SELECT sync_type FROM public.business WHERE id = v_biz) = 'hybrid' THEN
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSIF p_step = 'finish_to_cloud' AND v_req = 'cloud' THEN
    -- SYNC BARRIER step 4a (0142): the shared cloud counters go past this business's ids before the cloud writes for it
    PERFORM public.fn_move_cloud_counters(v_biz);
    -- APPROVAL CHECK, last time (0078): from now on set_pending_order_status refuses this business, so a line approved on the
    -- local server whose step 2 never reached the cloud is finished here, from the line itself (synced and compared by the
    -- barrier); otherwise the order would expire while it is on a bill
    UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at,
           updated_at = pg_catalog.now()
      FROM public.reservation_order ro
     WHERE p.id_business = v_biz AND p.status = 'pending'
       AND ro.id_business = v_biz AND ro.id_reservation_order_pending = p.id;
    UPDATE public.business SET sync_type = 'cloud' WHERE id = v_biz;
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'this step does not match the switch in progress', 'business_sync', v_biz);
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz));
END
$$;

-- sql/rpc/go_back_to_cloud.sql
CREATE OR REPLACE FUNCTION public.go_back_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, password typed in the last 10 minutes

  UPDATE public.business_sync SET switch_requested_to = NULL, id_local_server = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'hybrid';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no switch to hybrid is in progress', 'business_sync', l.o_id_business); END IF;
  PERFORM public.fn_move_cloud_counters(l.o_id_business);   -- rows already pushed keep their ids (0142)
  UPDATE public.business SET sync_type = 'cloud' WHERE id = l.o_id_business;
  -- the record (0048): written after sync_type is 'cloud' again, so the cloud's Log takes it
  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('sync_type', 'cloud', 'switch_cancelled', true), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('sync_type', 'cloud');
END
$$;

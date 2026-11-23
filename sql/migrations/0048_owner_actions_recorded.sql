-- 0048_owner_actions_recorded
--
-- RUNS ON: cloud
-- WHAT:    approve_local_server, request_mode_switch, go_back_to_cloud and close_business leave a record: a Log row (in cloud
--          mode; a hybrid business's Log on the cloud is read-only, SYNC LOCK GUARD) and, for pairing and mode-switch
--          requests, business_sync.server_approved_at / switch_requested_at (0047) in every mode. set_owner_pos_login
--          already writes one through update_staff.
-- WHY:     Owner security actions left no record (attack plan round 2, G3). Example: someone with the owner's phone pairs
--          their own laptop as the server at 02:00; the shop PC is switched off, its unsent sales are lost, and the
--          history said nothing about who or when.
-- MATCHES: sql/rpc/approve_local_server.sql, request_mode_switch.sql, go_back_to_cloud.sql, close_business.sql

CREATE OR REPLACE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_old_server uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF p_id_local_server IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'which server?', NULL, NULL); END IF;
  SELECT id_local_server INTO v_old_server FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  -- the record (0048): a Log row where the cloud's Log takes writes (cloud mode); server_approved_at always
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('id_local_server', pg_catalog.jsonb_build_object('old_value', v_old_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;

CREATE OR REPLACE FUNCTION public.request_mode_switch(p_to public.sync_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_mode public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT sync_type INTO v_mode FROM public.business WHERE id = l.o_id_business;
  IF p_to IS NULL OR p_to = v_mode THEN PERFORM public.fn_raise('INVALID_VALUE', 'the business is already in this mode', 'business', l.o_id_business); END IF;
  IF p_to = 'hybrid' AND NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your POS username and password first', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.business_sync SET switch_requested_to = p_to::text, switch_requested_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  -- the record (0048): a Log row in cloud mode (a request to hybrid); switch_requested_at always
  IF v_mode = 'cloud' THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('switch_requested_to', p_to), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('switch_requested_to', p_to);
END
$$;

CREATE OR REPLACE FUNCTION public.go_back_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  UPDATE public.business_sync SET switch_requested_to = NULL, id_local_server = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'hybrid';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no switch to hybrid is in progress', 'business_sync', l.o_id_business); END IF;
  UPDATE public.business SET sync_type = 'cloud' WHERE id = l.o_id_business;
  -- the record (0048): written after sync_type is 'cloud' again, so the cloud's Log takes it
  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('sync_type', 'cloud', 'switch_cancelled', true), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('sync_type', 'cloud');
END
$$;

CREATE OR REPLACE FUNCTION public.close_business()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  -- the record (0048), before closing: once closed_at is set every write of the business is refused
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business', l.o_id_business, 'update', pg_catalog.jsonb_build_object('closed', true), l.o_id_staff, NULL);
  END IF;
  UPDATE public.business SET closed_at = pg_catalog.now() WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'switch the business to cloud mode first', 'business', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('closed', true);
END
$$;

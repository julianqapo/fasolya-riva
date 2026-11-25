-- 0095_waiting_server_approval
--
-- RUNS ON: cloud
-- WHAT:    SERVER APPROVAL RULE, the functions. request_local_server: any active staff member (the owner too) logged in
--          on a new shop PC asks for it to become the server; it waits in business_sync.pending_local_server, replacing
--          any older waiting request. approve_local_server now approves only that waiting PC, the one the owner was
--          shown (SERVER_NOT_PENDING otherwise), still owner only with a fresh email login, and clears the request.
--          reject_local_server: the owner says no; nothing else changes.
-- WHY:     the owner had to be at the new PC to connect it, and nothing stopped a connection the owner never saw coming.
--          Example: Riva's cashier sets up the new mini-PC on Monday morning; Riva approves it from her phone at home.
-- MATCHES: sql/rpc/request_local_server.sql, approve_local_server.sql, reject_local_server.sql; sql/RULES.md SERVER
--          APPROVAL RULE, ONE ACTIVE SERVER RULE, OWNER REAUTH RULE, ERROR LAYERS RULE

-- rpc/request_local_server.sql
CREATE FUNCTION public.request_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  IF p_id_local_server IS NULL OR p_id_local_server IS NOT DISTINCT FROM s.id_local_server THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this PC has no id, or it is already the server', 'business_sync', l.o_id_business);
  END IF;
  UPDATE public.business_sync SET pending_local_server = p_id_local_server, pending_requested_by = l.o_id_staff,
         pending_requested_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update', pg_catalog.jsonb_build_object('pending_local_server',
      pg_catalog.jsonb_build_object('old_value', s.pending_local_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('pending_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.request_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_local_server(uuid) TO authenticated;

-- rpc/reject_local_server.sql
CREATE FUNCTION public.reject_local_server()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_pending uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  SELECT pending_local_server INTO v_pending FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  IF v_pending IS NULL THEN
    PERFORM public.fn_raise('SERVER_NOT_PENDING', 'no PC is waiting for approval', 'business_sync', l.o_id_business);
  END IF;
  UPDATE public.business_sync SET pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL,
         updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update', pg_catalog.jsonb_build_object('rejected_local_server', v_pending),
      l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('rejected', v_pending);
END
$$;
ALTER FUNCTION public.reject_local_server() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.reject_local_server() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.reject_local_server() TO authenticated;

-- rpc/approve_local_server.sql
CREATE OR REPLACE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old_server uuid; v_pending uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login made in the last 10 minutes

  SELECT id_local_server, pending_local_server INTO v_old_server, v_pending FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  -- SERVER APPROVAL RULE: only the PC that is waiting, and the one the owner saw (a newer request replaced it otherwise)
  IF p_id_local_server IS NULL OR p_id_local_server IS DISTINCT FROM v_pending THEN
    PERFORM public.fn_raise('SERVER_NOT_PENDING', 'this PC is not the one waiting for approval', 'business_sync', l.o_id_business);
  END IF;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
         pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  -- the record (0048): a Log row where the cloud's Log takes writes (cloud mode); server_approved_at always
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('id_local_server', pg_catalog.jsonb_build_object('old_value', v_old_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.approve_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_local_server(uuid) TO authenticated;

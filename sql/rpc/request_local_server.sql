-- request_local_server(p_id_local_server uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SERVER APPROVAL RULE: a staff member logged in on a new shop PC asks for it to become the business's
--            server. The PC only waits (business_sync.pending_local_server): it is not the server, the cloud refuses
--            every call it makes (SERVER_REPLACED), and the current server keeps working until the owner approves it
--            (approve_local_server). One request at a time: a new one replaces the waiting one.
-- INPUTS:    p_id_local_server: the new PC's own id, made by the PC at install (device)
-- OUTPUT:    {"pending_local_server": the id}
-- TABLES:    business_sync (update), business (read), log (insert, cloud mode)
-- LOCKS:     the business lock and staff row (fn_staff_login), then the business_sync row FOR UPDATE
-- CHECKS:    any active staff member of the business, the owner too (fn_staff_login: NO_PERMISSION, STAFF_INACTIVE,
--            LOGIN_AGAIN); a PC id (INVALID_VALUE); not the PC that is already the server (INVALID_VALUE)
-- RECORD:    the request itself (who, when) on business_sync; a Log row in cloud mode (a hybrid business's Log on the
--            cloud is read-only, as for approve_local_server)
-- CALLED BY: the shop PC's setup page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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

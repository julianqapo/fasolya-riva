-- disconnect_local_server() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SERVER APPROVAL RULE (0409, owner 2026-12-25): the owner disconnects the business's active shop PC from
--            the cloud (stopping printer PC use, retiring or selling the PC, or after moving back from hybrid to cloud).
--            Allowed only in cloud mode with no switch in progress (a hybrid business must move back to the cloud first
--            so no unsent orders are lost, and an in-progress switch to hybrid uses go_back_to_cloud).
--            Clears id_local_server and the PC's reported status/version fields so the old PC loses its cloud tokens
--            immediately (SERVER_REPLACED / SERVER_NOT_ACTIVE); any waiting pairing request is left alone.
-- INPUTS:    none
-- OUTPUT:    {"disconnected": the PC's id}
-- TABLES:    business_sync (update), business (read), log (insert)
-- LOCKS:     the business lock and staff row (fn_staff_login), then the business_sync row FOR UPDATE
-- CHECKS:    owner only, from the owner's email login at any time (EMAIL_LOGIN_NEEDED, OWNER REAUTH RULE: a POS login
--            is refused); cloud mode with no switch in progress (INVALID_VALUE); a shop PC is connected (NOT_FOUND)
-- RECORD:    a Log row with the disconnected server's id
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, EMAIL_LOGIN_NEEDED, INVALID_VALUE, NOT_FOUND

CREATE FUNCTION public.disconnect_local_server()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_sync_type public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time; never the POS login

  SELECT sync_type INTO v_sync_type FROM public.business WHERE id = l.o_id_business;
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  IF v_sync_type <> 'cloud' OR s.switch_requested_to IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'move the business to the cloud before disconnecting the shop PC', 'business_sync', l.o_id_business);
  END IF;
  IF s.id_local_server IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no shop PC is connected to this business', 'business_sync', l.o_id_business);
  END IF;

  UPDATE public.business_sync
     SET id_local_server = NULL, server_approved_at = NULL, last_applied_queue_id = NULL,
         copy_rows = NULL, copy_total = NULL, copy_reported_at = NULL,
         unsent_count = NULL, unsent_reported_at = NULL,
         photos_fetched = NULL, photos_to_fetch = NULL, photos_sent = NULL, photos_to_send = NULL, photos_reported_at = NULL,
         server_version = NULL, server_version_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;

  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('disconnected_local_server', s.id_local_server), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('disconnected', s.id_local_server);
END
$$;
ALTER FUNCTION public.disconnect_local_server() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.disconnect_local_server() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.disconnect_local_server() TO authenticated;

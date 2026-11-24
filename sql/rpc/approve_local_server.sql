-- approve_local_server(p_id_local_server uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Pairing (ONE ACTIVE SERVER RULE): the owner approves a local server; it becomes the business's one active server and any
--            older one is switched off for good at its next call (SERVER_REPLACED). The app warns first that anything the old
--            server has not sent is lost. The cloud's sync position starts again (last_applied_queue_id = NULL, SYNC POSITION
--            RULE): the new server numbers its queue from 1.
-- INPUTS:    see the signature
-- OUTPUT:    {...}
-- TABLES:    business_sync (update), business (read), log (insert, cloud mode)
-- LOCKS:     the business lock (fn_staff_login), then the rows
-- CHECKS:    owner only, from the owner's email login with the password typed again in the last 10 minutes
--            (REAUTH_NEEDED, OWNER REAUTH RULE: a POS login is refused); a server id (INVALID_VALUE)
-- RECORD:    a Log row with the old and new server in cloud mode; business_sync.server_approved_at always (0048: a
--            hybrid business's Log on the cloud is read-only)
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, REAUTH_NEEDED, INVALID_VALUE

CREATE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_old_server uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, password typed in the last 10 minutes

  IF p_id_local_server IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'which server?', NULL, NULL); END IF;
  SELECT id_local_server INTO v_old_server FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
         updated_at = pg_catalog.now()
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

-- approve_local_server(p_id_local_server uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Pairing (ONE ACTIVE SERVER RULE): the owner approves a local server; it becomes the business's one active server and any
--            older one is switched off for good at its next call (SERVER_REPLACED). The app warns first that anything the old
--            server has not sent is lost.
-- INPUTS:    see the signature
-- OUTPUT:    {...}
-- TABLES:    business_sync, business (update)
-- LOCKS:     the business lock (fn_staff_login), then the rows
-- CHECKS:    owner only; a server id (INVALID_VALUE)
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF p_id_local_server IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'which server?', NULL, NULL); END IF;
  UPDATE public.business_sync SET id_local_server = p_id_local_server, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.approve_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_local_server(uuid) TO authenticated;

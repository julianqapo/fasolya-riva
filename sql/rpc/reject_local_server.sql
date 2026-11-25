-- reject_local_server() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SERVER APPROVAL RULE: the owner says no to the PC waiting to become the server. Nothing else changes: the
--            current server keeps working.
-- INPUTS:    none (there is at most one waiting PC)
-- OUTPUT:    {"rejected": the PC's id}
-- TABLES:    business_sync (update), business (read), log (insert, cloud mode)
-- LOCKS:     the business lock and staff row (fn_staff_login), then the business_sync row FOR UPDATE
-- CHECKS:    owner only (NO_PERMISSION); any owner login, POS too: saying no switches nothing off, so it needs no fresh
--            email login (OWNER REAUTH RULE, listed in guard S08); a PC is waiting (SERVER_NOT_PENDING)
-- RECORD:    a Log row in cloud mode
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, SERVER_NOT_PENDING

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

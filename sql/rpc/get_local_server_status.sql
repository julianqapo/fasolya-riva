-- get_local_server_status() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner's Shop PC card in Settings (SERVER APPROVAL RULE): whether a shop PC is the business's server and
--            since when, the PC waiting for the owner's answer (who asked and when, and its id, which approve_local_server
--            takes so the owner approves exactly the PC shown), the mode, and whether the owner's POS login is set (needed
--            before switching to the shop PC, LOCAL LOGIN RULE).
-- INPUTS:    none
-- OUTPUT:    {"sync_type", "switch_requested_to", "has_server", "approved_at", "owner_pos_login",
--             "pending": null | {"id", "requested_by" (the staff member's username; null when the owner asked), "by_owner", "requested_at"}}
-- TABLES:    business, business_sync, staff (read)
-- LOCKS:     the business lock (fn_staff_login), so it never reads in the middle of an approval
-- CHECKS:    the owner only (NO_PERMISSION)
-- CALLED BY: settings (owner), on the cloud address; a hybrid business too, whose cloud copy is otherwise view only
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Reads only.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.get_local_server_status()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_type public.sync_type; w record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business;
  SELECT sync_type INTO v_type FROM public.business WHERE id = l.o_id_business;
  SELECT username, is_admin INTO w FROM public.staff WHERE id_business = l.o_id_business AND id = s.pending_requested_by;
  RETURN pg_catalog.jsonb_build_object('sync_type', v_type, 'switch_requested_to', s.switch_requested_to,
    'has_server', s.id_local_server IS NOT NULL,
    'approved_at', CASE WHEN s.id_local_server IS NOT NULL THEN s.server_approved_at END,
    'owner_pos_login', EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL),
    'pending', CASE WHEN s.pending_local_server IS NOT NULL THEN pg_catalog.jsonb_build_object('id', s.pending_local_server,
      'requested_by', CASE WHEN w.is_admin THEN NULL ELSE w.username END, 'by_owner', COALESCE(w.is_admin, false),
      'requested_at', s.pending_requested_at) END);
END
$$;
ALTER FUNCTION public.get_local_server_status() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_local_server_status() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_local_server_status() TO authenticated;

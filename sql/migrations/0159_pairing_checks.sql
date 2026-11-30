-- 0159_pairing_checks
--
-- RUNS ON: cloud
-- WHAT:    check_local_server: the signing function's check that a shop PC asking for its cloud logins is the business's
--          active local server (TOKEN SIGNING RULE b). get_local_server_status: the owner's view of the shop PC, the one
--          waiting for an answer included.
-- WHY:     Pairing (CLAUDE.md section 2, Installation and pairing): a staff member asks from the new PC
--          (request_local_server) and only the owner approves it (approve_local_server), but the owner could not see who
--          asked or which PC, and an approved PC had no way to receive its cloud logins.
--          Example: Ali sets up the new mini-PC at 09:10; Riva's Settings shows "Ali asked at 09:10" and she approves it;
--          a minute later the PC holds its logins and starts copying the restaurant.
-- MATCHES: sql/rpc/check_local_server.sql, sql/rpc/get_local_server_status.sql; sql/RULES.md SERVER APPROVAL RULE
CREATE FUNCTION public.check_local_server(p_organization_slug text, p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE b record; s public.business_sync%ROWTYPE;
BEGIN
  SELECT z.id, z.closed_at, z.sync_type, t.name AS type INTO b
    FROM public.business z JOIN public.business_type t ON t.id = z.id_business_type
   WHERE z.organization_slug = pg_catalog.lower(pg_catalog.btrim(COALESCE(p_organization_slug, '')));
  IF NOT FOUND OR p_id_local_server IS NULL THEN RETURN '{"ok": false, "code": "SERVER_NOT_ACTIVE"}'::jsonb; END IF;
  SELECT * INTO s FROM public.business_sync WHERE id_business = b.id;
  IF s.id_local_server IS NOT DISTINCT FROM p_id_local_server THEN
    IF b.closed_at IS NOT NULL THEN RETURN '{"ok": false, "code": "BUSINESS_CLOSED"}'::jsonb; END IF;
    RETURN pg_catalog.jsonb_build_object('ok', true, 'id_business', b.id, 'type', b.type, 'sync_type', b.sync_type,
      'switch_requested_to', s.switch_requested_to);
  END IF;
  IF s.pending_local_server IS NOT DISTINCT FROM p_id_local_server THEN RETURN '{"ok": false, "code": "SERVER_NOT_APPROVED"}'::jsonb; END IF;
  RETURN '{"ok": false, "code": "SERVER_NOT_ACTIVE"}'::jsonb;
END
$$;
ALTER FUNCTION public.check_local_server(text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_local_server(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_local_server(text, uuid) TO fasolya_login;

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

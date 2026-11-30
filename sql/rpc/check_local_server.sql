-- check_local_server(p_organization_slug text, p_id_local_server uuid) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Pairing (CLAUDE.md section 2, Installation and pairing, step 3; TOKEN SIGNING RULE b): the signing function asks
--            whether the shop PC asking for its cloud logins is the business's active local server. Only then does it sign
--            that PC's device token and sync token, carrying the business it read here, never one the PC sent. The PC asks
--            again every day for fresh tokens, so a PC switched off (a newer one approved, ONE ACTIVE SERVER RULE) gets none.
-- INPUTS:    the business's link name and the PC's own id (made by the PC at install and sent once in request_local_server;
--            it is the PC's credential: never shown on a screen except to the owner who approves it)
-- OUTPUT:    {"ok": true, "id_business", "type", "sync_type", "switch_requested_to"} for the active server;
--            {"ok": false, "code": "SERVER_NOT_APPROVED"} for the PC waiting for the owner; {"ok": false, "code":
--            "SERVER_NOT_ACTIVE"} for any other PC or link name (the same answer, so it never tells whether a business exists);
--            {"ok": false, "code": "BUSINESS_CLOSED"} for the active PC of a closed business (CLOSED BUSINESS RULE).
--            Returned, not raised, like check_staff_password.
-- TABLES:    business, business_type, business_sync (read)
-- LOCKS:     none (a read; the tokens it leads to are refused by fn_server_login the moment the PC is no longer active)
-- CHECKS:    the link name and the PC id as above
-- CALLED BY: the cloud's signing function (cloud/functions/staff-login, kind 'server'), as the role fasolya_login
-- ACCESS:    granted only to fasolya_login, never to a login. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    none raised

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

-- check_local_server(p_secret text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Pairing (CLAUDE.md section 2, Installation and pairing, step 3; TOKEN SIGNING RULE b): a shop PC shows its secret
--            and the signing function asks which business approved it. Only then does it sign that PC's device token and sync
--            token, carrying the business and the PC's id it read here, never ones the PC sent. The PC asks at every start and
--            again every day, so a PC switched off (a newer one approved, ONE ACTIVE SERVER RULE) gets none.
--            The business comes from the secret alone (SHOP PC SECRET RULE): the PC saves nowhere which one it serves.
--            (Replaced 2026-12-03, owner: the business's link name and the PC's id were enough. The link name is public and the
--            id stood in the Log, so staff who read the Log could have acted as the shop PC from home.)
-- INPUTS:    p_secret: the PC's own secret, made from its key (device); never saved, only its fingerprint is compared
-- OUTPUT:    {"ok": true, "id_business", "slug", "type", "sync_type", "switch_requested_to", "id_local_server"} for the active
--            server; {"ok": false, "code": "SERVER_NOT_APPROVED", "slug", "asked_by", "asked_at"} for the PC waiting for the
--            owner (asked by several businesses, which one person may do by mistake: the newest); {"ok": false, "code":
--            "BUSINESS_CLOSED"} for the active PC of a closed business (CLOSED BUSINESS RULE); {"ok": false, "code":
--            "SERVER_NOT_ACTIVE"} for anything else.
--            Returned, not raised, like check_staff_password.
-- TABLES:    business, business_type, business_sync, staff (read)
-- LOCKS:     none (a read; the tokens it leads to are refused by fn_server_login the moment the PC is no longer active)
-- CHECKS:    the secret as above. It finds the business, so it filters by the secret's fingerprint, which at most one business
--            has as its active PC (business_sync_id_local_server_key)
-- CALLED BY: the cloud's signing function (cloud/functions/staff-login, kind 'server'), as the role fasolya_login
-- ACCESS:    granted only to fasolya_login, never to a login. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    none raised

CREATE FUNCTION public.check_local_server(p_secret text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pc uuid := public.fn_shop_pc_id(p_secret); b record;
BEGIN
  SELECT z.id, z.organization_slug, z.closed_at, z.sync_type, t.name AS type, s.switch_requested_to INTO b
    FROM public.business_sync s JOIN public.business z ON z.id = s.id_business JOIN public.business_type t ON t.id = z.id_business_type
   WHERE s.id_local_server = v_pc;
  IF FOUND THEN
    IF b.closed_at IS NOT NULL THEN RETURN '{"ok": false, "code": "BUSINESS_CLOSED"}'::jsonb; END IF;
    RETURN pg_catalog.jsonb_build_object('ok', true, 'id_business', b.id, 'slug', b.organization_slug, 'type', b.type,
      'sync_type', b.sync_type, 'switch_requested_to', b.switch_requested_to, 'id_local_server', v_pc);
  END IF;
  SELECT z.organization_slug, w.username, s.pending_requested_at INTO b
    FROM public.business_sync s JOIN public.business z ON z.id = s.id_business
    JOIN public.staff w ON w.id_business = s.id_business AND w.id = s.pending_requested_by
   WHERE s.pending_local_server = v_pc AND z.closed_at IS NULL
   ORDER BY s.pending_requested_at DESC LIMIT 1;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'SERVER_NOT_APPROVED', 'slug', b.organization_slug,
      'asked_by', b.username, 'asked_at', b.pending_requested_at);
  END IF;
  RETURN '{"ok": false, "code": "SERVER_NOT_ACTIVE"}'::jsonb;
END
$$;
ALTER FUNCTION public.check_local_server(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_local_server(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_local_server(text) TO fasolya_login;

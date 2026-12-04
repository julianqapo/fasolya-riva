-- 0213_shop_pc_secret
--
-- RUNS ON: cloud
-- WHAT:    SHOP PC SECRET RULE: the cloud keeps only the fingerprint of a shop PC's secret (fn_shop_pc_id). A PC asks to become
--          the server (request_local_server) and asks for its logins (check_local_server) with the secret itself; the business
--          is found from it alone. approve_local_server refuses a PC that is another business's server (SERVER_ELSEWHERE).
-- WHY:     The PC's id worked as its password: with it and the business's public link name the signing function gave the
--          shop PC's logins, and the id stood in the Log. Example: Omar, who may read reports, copies the id from the Log at
--          home, gets the shop PC's logins and sends made-up bills to the cloud as if they came from the restaurant.
-- SAFE:    The two functions' old inputs are gone on purpose (an id would still open the door). The signing function is
--          deployed with this migration. A PC approved before it is no longer known by its old id and is approved once more;
--          no shop uses Fasolya yet.
-- MATCHES: sql/rpc/fn_shop_pc_id.sql, sql/rpc/check_local_server.sql, sql/rpc/request_local_server.sql,
--          sql/rpc/approve_local_server.sql; sql/RULES.md SHOP PC SECRET RULE
DROP FUNCTION public.check_local_server(text, uuid);
DROP FUNCTION public.request_local_server(uuid);

CREATE FUNCTION public.fn_shop_pc_id(p_secret text)
RETURNS uuid
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_secret ~ '^[A-Za-z0-9_-]{43}$'
    THEN pg_catalog.encode(pg_catalog.substring(pg_catalog.sha256(pg_catalog.convert_to(p_secret, 'UTF8')), 1, 16), 'hex')::uuid END
$$;
ALTER FUNCTION public.fn_shop_pc_id(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_shop_pc_id(text) FROM PUBLIC;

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

CREATE FUNCTION public.request_local_server(p_secret text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; s public.business_sync%ROWTYPE; v_pc uuid := public.fn_shop_pc_id(p_secret);
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  SELECT * INTO s FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  IF v_pc IS NULL OR v_pc IS NOT DISTINCT FROM s.id_local_server THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this PC has no secret, or it is already the server', 'business_sync', l.o_id_business);
  END IF;
  UPDATE public.business_sync SET pending_local_server = v_pc, pending_requested_by = l.o_id_staff,
         pending_requested_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update', pg_catalog.jsonb_build_object('pending_local_server',
      pg_catalog.jsonb_build_object('old_value', s.pending_local_server, 'new_value', v_pc)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('pending_local_server', v_pc);
END
$$;
ALTER FUNCTION public.request_local_server(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_local_server(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_local_server(text) TO authenticated;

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
  BEGIN
    UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
           pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('SERVER_ELSEWHERE', 'this PC is already another business''s server', 'business_sync', l.o_id_business);
  END;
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

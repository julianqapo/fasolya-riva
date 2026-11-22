-- fn_server_login() RETURNS bigint
--
-- RUNS ON:   cloud only
-- PURPOSE:   The first line of every function a business's local server calls on the cloud: the login must be that business's
--            sync account or printer server (login_kind 'sync' or 'server'), and its server id must be the business's one
--            active local server (ONE ACTIVE SERVER RULE).
-- INPUTS:    none (reads the JWT claims)
-- OUTPUT:    the business id
-- TABLES:    business_sync (read)
-- LOCKS:     the business lock (fn_block_on_lockdown is not used: the
--            cloud copy of a hybrid business is read-only for staff, not for these steps)
-- CHECKS:    a server login (NO_PERMISSION); the active server (SERVER_REPLACED)
-- CALLED BY: set_pending_order_status, read_bill_joins,
--            list_deleted_customers, mark_lines_printed
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.fn_server_login()
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') NOT IN ('sync', 'server') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a local server login', NULL, NULL);
  END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT id_local_server INTO v_server FROM public.business_sync WHERE id_business = v_biz;
  IF v_server IS NULL OR v_server::text <> COALESCE(v_claims ->> 'id_local_server', '') THEN
    PERFORM public.fn_raise('SERVER_REPLACED', 'this server is not the business''s active server', 'business_sync', v_biz);
  END IF;
  RETURN v_biz;
END
$$;
ALTER FUNCTION public.fn_server_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_server_login() FROM PUBLIC;

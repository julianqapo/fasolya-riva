-- report_server_version(p_version text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The business's active shop PC tells the cloud which version of our program it runs, so the admin app shows
--            which shops run which version (business_sync.server_version, 0376). Called by the PC's error log worker each
--            time it starts (shop-pc/server/src/cloud/logs.ts), in both modes: a hybrid shop PC and a cloud business's
--            printer PC alike.
--            Why not inside report_local_server: that one refuses a cloud-mode business (SYNC_NOT_HYBRID), and a cloud
--            business's printer PC needs its security fixes as much.
-- INPUTS:    p_version  the program's version, x.y.z (each part 1 to 5 digits)
-- OUTPUT:    {"ok": true}
-- TABLES:    business_sync (update: server_version, server_version_at)
-- LOCKS:     the business lock (fn_server_login), then the business_sync row by its UPDATE
-- CHECKS:    the business's active local server (fn_server_login: NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED); the
--            version x.y.z (INVALID_VALUE; the table's business_sync_version_check holds the same, DATABASE IS THE GATE)
-- CALLED BY: the local server program (shop-pc/server/src/cloud/logs.ts), with its device or sync token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: it is
--            the PC's own state, not a change anyone made (P10 list, sql_test/attack/04_direct_writes_and_functions.sql).
--            A second report of the same version only moves server_version_at: harmless, so no request key.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, INVALID_VALUE

CREATE FUNCTION public.report_server_version(p_version text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF p_version IS NULL OR p_version !~ '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the version is x.y.z', 'business_sync', v_biz);
  END IF;
  UPDATE public.business_sync SET server_version = p_version, server_version_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('ok', true);
END
$$;
ALTER FUNCTION public.report_server_version(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_server_version(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_server_version(text) TO authenticated;

-- 0377_report_server_version
--
-- RUNS ON: cloud
-- WHAT:    New report_server_version(p_version): the business's active shop PC tells the cloud which version of our program
--          it runs; saved in business_sync.server_version and server_version_at (0376). The PC's error log worker calls it
--          each time it starts, in both modes.
-- WHY:     Owner, 2026-12-20: the admin app must see which shops are on an old or withdrawn version. report_local_server
--          could not carry it: it refuses a cloud-mode business, whose printer PC needs its fixes as much.
-- SAFE:    A new function; no input of any other function changes. A shop PC one version back never calls it, so its
--          version stays empty until it updates.
-- MATCHES: sql/rpc/report_server_version.sql
-- TESTS:   sql_test/attack/117_admin_tables.sql

-- sql/rpc/report_server_version.sql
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

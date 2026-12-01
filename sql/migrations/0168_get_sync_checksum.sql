-- 0168_get_sync_checksum
--
-- RUNS ON: cloud
-- WHAT:    get_sync_checksum: the cloud's checksum of one synced table of the business, for the shop PC's daily comparison
--          (SYNC HEALTH RULE), called with its sync token.
-- WHY:     fn_sync_checksum is granted only to the shop PC's own database role, which the cloud does not have, so the shop
--          PC had no way to ask the cloud for its checksum and the two copies were never compared (pending-issues.md, the
--          daily comparison). Example: the cloud is restored from a backup older than 30 days and loses Riva's paid bill;
--          nothing noticed it.
-- MATCHES: sql/rpc/get_sync_checksum.sql
CREATE FUNCTION public.get_sync_checksum(p_table text, p_columns text[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'only a hybrid business has a shop PC copy to compare', 'business', v_biz);
  END IF;
  -- the synced tables are exactly those with the SYNC LOCK GUARD (as download_rows): no second list to keep
  IF p_table IS NULL OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.pg_class c
        WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relname = p_table
          AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard'))
     OR COALESCE(pg_catalog.cardinality(p_columns), 0) = 0 OR pg_catalog.array_position(p_columns, NULL) IS NOT NULL
     OR '' = ANY (p_columns) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a synced table and its columns', NULL, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('checksum', public.fn_sync_checksum(p_table, v_biz, p_columns));
END
$$;
ALTER FUNCTION public.get_sync_checksum(text, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_sync_checksum(text, text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sync_checksum(text, text[]) TO authenticated;

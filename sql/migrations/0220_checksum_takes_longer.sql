-- 0220_checksum_takes_longer
--
-- RUNS ON: cloud
-- WHAT:    get_sync_checksum may take up to 55 seconds (SYNC HEALTH RULE, SYNC BARRIER step 4).
-- WHY:     The cloud stops every call after 8 seconds, and the checksum of one table of a busy year takes longer, so the daily
--          comparison failed every night and the move back to the cloud could never finish. Example: Riva moves back after a year
--          with 110,000 order lines: her shop was locked again and again and nothing ever moved.
-- SAFE:    The same function with its own time limit; it only reads. Supabase's API takes the limit from the function.
-- MATCHES: sql/rpc/get_sync_checksum.sql

-- rpc/get_sync_checksum.sql
CREATE OR REPLACE FUNCTION public.get_sync_checksum(p_table text, p_columns text[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET statement_timeout = '55s'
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

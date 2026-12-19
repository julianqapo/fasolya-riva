-- fn_sync_compare_columns(p_with_log boolean) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC HEALTH RULE, daily check: the tables and columns the comparison covers, the same list for its start and
--            its finish: every synced table (those with the SYNC LOCK GUARD) with its columns on this server, in column
--            order; the Log only when p_with_log (its old rows are all copied); never product_img.local_path (a path on
--            this PC's disk the cloud does not have, which would make every photo differ).
-- INPUTS:    whether the Log is compared
-- OUTPUT:    {table name: [column names]}
-- TABLES:    the catalog only
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: start_sync_comparison, finish_sync_comparison, sync_barrier_progress ('drained'), none of whose lists is
--            read since 2026-12-19 (owner: no count against the cloud, SYNC HEALTH RULE)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_sync_compare_columns(p_with_log boolean)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_object_agg(c.relname, (
           SELECT pg_catalog.jsonb_agg(a.attname ORDER BY a.attnum) FROM pg_catalog.pg_attribute a
            WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
              AND NOT (c.relname = 'product_img' AND a.attname = 'local_path'))), '{}'::jsonb)
    FROM pg_catalog.pg_class c
   WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND (p_with_log OR c.relname <> 'log')
     AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard')
$$;
ALTER FUNCTION public.fn_sync_compare_columns(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_compare_columns(boolean) FROM PUBLIC;

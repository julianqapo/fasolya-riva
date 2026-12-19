-- get_sync_checksum(p_table text, p_columns text[]) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYNC HEALTH RULE, daily check: the cloud's checksum of one synced table of the business, over the columns the
--            shop PC named (the columns both servers have: the PC sends its own list, so a column the cloud already has and
--            the PC not yet, right after an update, is left out). The shop PC compares it with its own
--            (finish_sync_comparison) and writes SYNC_CHECKSUM_MISMATCH to the developer's log when they differ.
--            One table a call, and up to 55 seconds for it (0220, statement_timeout, which Supabase's API takes over from the
--            function; its own limit of 8 seconds a call holds for everything else). Why: one table of a busy year takes longer
--            than 8 seconds; the daily comparison then never finished, nor did the move back to the cloud. Example: Riva's
--            110,000 order lines of one year.
-- INPUTS:    the table (one of the synced tables: those with the SYNC LOCK GUARD) and its columns
-- OUTPUT:    {"checksum": "<row count>"} (fn_sync_checksum; since 0240 the count alone, owner 2026-12-06)
-- TABLES:    that table (read), business (read)
-- LOCKS:     the business lock (fn_server_login): no push of this business lands in the middle of the count
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business is hybrid (SYNC_NOT_HYBRID:
--            a cloud-mode business has no shop PC copy to compare); a synced table and at least one column, no empty
--            name (INVALID_VALUE). The table name comes from the catalog list, never used before it is found there.
-- CALLED BY: nothing since 2026-12-19 (owner; before, the shop PC's sync worker once a day per table and before the move):
--            nothing is counted against the cloud, daily or before the move: an empty sync queue already says the cloud has
--            everything (sql/RULES.md: SYNC HEALTH RULE, SYNC BARRIER step 4). Kept because the schema only grows (CLAUDE.md
--            section 2, Database rules 1).
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, INVALID_VALUE

CREATE FUNCTION public.get_sync_checksum(p_table text, p_columns text[])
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

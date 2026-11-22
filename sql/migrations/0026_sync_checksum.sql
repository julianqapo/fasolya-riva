-- 0026_sync_checksum
--
-- RUNS ON: both
-- WHAT:    fn_sync_checksum, the one way both servers turn a business's rows of a synced table into the same text.
-- WHY:     SYNC HEALTH RULE (daily comparison) and SYNC BARRIER step 4 (the check before a switch to cloud); a false
--          mismatch would make the switch refuse forever.
-- MATCHES: sql/rpc/fn_sync_checksum.sql

-- rpc/fn_sync_checksum.sql
CREATE FUNCTION public.fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[])
RETURNS text
LANGUAGE plpgsql
SET search_path = ''
SET timezone = 'UTC'
AS $$
DECLARE v_pk text; v_out text;
BEGIN
  SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY pg_catalog.array_position(i.indkey::int2[], a.attnum)) INTO v_pk
    FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
   WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(p_table))::regclass AND i.indisprimary;
  EXECUTE pg_catalog.format('SELECT pg_catalog.count(*) || '':'' || pg_catalog.md5(COALESCE(pg_catalog.string_agg(r::text, ''|'' ORDER BY ord), ''''))
     FROM (SELECT (SELECT pg_catalog.jsonb_object_agg(k, v) FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(t)) e(k, v) WHERE k = ANY ($2)) r,
                  pg_catalog.row_number() OVER (ORDER BY %s) ord
             FROM public.%I t WHERE t.id_business = $1) s', v_pk, p_table)
    INTO v_out USING p_id_business, p_columns;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_sync_checksum(text, bigint, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_checksum(text, bigint, text[]) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.fn_sync_checksum(text, bigint, text[]) TO fasolya_local_server;

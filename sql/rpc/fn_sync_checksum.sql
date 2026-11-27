-- fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[]) RETURNS text
--
-- RUNS ON:   both
-- PURPOSE:   HOW THE CHECKSUM IS CALCULATED (SYNC HEALTH RULE, SYNC BARRIER step 4): the same text on both servers for the same data:
--            UTC times, rows in primary key order, only the columns both servers have; returns '<row count>:<md5>'.
-- INPUTS:    the synced table, the business, the shared column list (product_img.local_path left out by the caller)
-- OUTPUT:    'count:md5'
-- TABLES:    that table (read)
-- LOCKS:     none (a read)
-- CHECKS:    none
-- CALLED BY: the daily comparison and the switch to cloud (both servers)
-- ACCESS:    SECURITY DEFINER (0128), granted only to fasolya_local_server, never to logins (it returns only a count and a
--            hash). SET search_path = ''.
--            Why its own rights: the shop PC's role may not write any table itself (WRITE-FLOW RULE); with the caller's
--            rights every call from it was refused (permission denied).
-- ERRORS:    none

CREATE FUNCTION public.fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[])
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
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

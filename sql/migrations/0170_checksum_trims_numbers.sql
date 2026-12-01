-- 0170_checksum_trims_numbers
--
-- RUNS ON: both
-- WHAT:    fn_jsonb_trim_scale (new) and fn_sync_checksum: every number in the checksum's text is written without trailing
--          zeros (24.000 → 24), inside JSON values too (HOW THE CHECKSUM IS CALCULATED, SYNC HEALTH RULE).
-- WHY:     A JSON value (log.details, a product's name) crosses between the servers through the programs, which write
--          24.000 as 24. The first real daily comparison on the development shop PC reported the Log as different (6 of
--          its 75 rows) although every row held the same values. A false alarm every night would teach the developer to
--          ignore the alert, and would make the switch to cloud (SYNC BARRIER step 4) refuse forever.
-- MATCHES: sql/rpc/fn_jsonb_trim_scale.sql, sql/rpc/fn_sync_checksum.sql; sql/RULES.md SYNC HEALTH RULE
CREATE FUNCTION public.fn_jsonb_trim_scale(p jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  RETURN CASE pg_catalog.jsonb_typeof(p)
    WHEN 'number' THEN pg_catalog.to_jsonb(pg_catalog.trim_scale(p::numeric))
    WHEN 'object' THEN COALESCE((SELECT pg_catalog.jsonb_object_agg(k, public.fn_jsonb_trim_scale(v)) FROM pg_catalog.jsonb_each(p) e(k, v)), '{}')
    WHEN 'array'  THEN COALESCE((SELECT pg_catalog.jsonb_agg(public.fn_jsonb_trim_scale(v) ORDER BY n)
                                   FROM pg_catalog.jsonb_array_elements(p) WITH ORDINALITY a(v, n)), '[]')
    ELSE p END;
END
$$;
ALTER FUNCTION public.fn_jsonb_trim_scale(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_jsonb_trim_scale(jsonb) FROM PUBLIC;

CREATE OR REPLACE FUNCTION public.fn_sync_checksum(p_table text, p_id_business bigint, p_columns text[])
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
     FROM (SELECT (SELECT pg_catalog.jsonb_object_agg(k, CASE pg_catalog.jsonb_typeof(v)
                                                         WHEN ''number'' THEN pg_catalog.to_jsonb(pg_catalog.trim_scale(v::numeric))
                                                         WHEN ''object'' THEN public.fn_jsonb_trim_scale(v)
                                                         WHEN ''array'' THEN public.fn_jsonb_trim_scale(v) ELSE v END)
                     FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(t)) e(k, v) WHERE k = ANY ($2)) r,
                  pg_catalog.row_number() OVER (ORDER BY %s) ord
             FROM public.%I t WHERE t.id_business = $1) s', v_pk, p_table)
    INTO v_out USING p_id_business, p_columns;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_sync_checksum(text, bigint, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_checksum(text, bigint, text[]) FROM PUBLIC;

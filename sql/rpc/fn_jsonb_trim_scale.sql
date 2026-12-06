-- fn_jsonb_trim_scale(p jsonb) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   HOW THE CHECKSUM IS CALCULATED (SYNC HEALTH RULE): the same JSON value with every number written without
--            trailing zeros (24.000 → 24, 1.50 → 1.5), inside objects and arrays too, so the two servers turn the same data
--            into the same text. Why: a JSON value crosses between the servers through the programs (the shop PC's copy, the
--            sync), and those write 24.000 as 24; the numbers are equal, but their text was not, and the checksum differed.
--            Example: the cloud's Log row says "old_value": 24.000, the shop PC's copy of it 24.
-- INPUTS:    any JSON value
-- OUTPUT:    the same value, its numbers trimmed; null stays null
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: nobody since 0240 (fn_sync_checksum counts rows now); kept, as functions are never removed
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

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

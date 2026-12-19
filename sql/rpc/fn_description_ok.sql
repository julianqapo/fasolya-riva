-- fn_description_ok(p_description jsonb) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   The table rule behind product.description (DATABASE IS THE GATE): empty (NULL), or an object whose keys are
--            only en, ar, syr and ku, each a text of 1 to 120 characters. A CHECK cannot loop over an object's keys by
--            itself, so it calls this.
-- INPUTS:    the description
-- OUTPUT:    true when it may be saved
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none of its own
-- CALLED BY: product_description_check (sql/tables/product.sql); set_product_description, to give its own error first
-- ACCESS:    internal (IMMUTABLE, no table read). SET search_path = ''. Run also by fasolya_sync_apply (0373), which saves a
--            hybrid shop PC's product rows on the cloud: a CHECK runs its function with the rights of whoever saves the row
--            (fn_name_valid says why).
-- ERRORS:    none

CREATE FUNCTION public.fn_description_ok(p_description jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_description IS NULL OR (pg_catalog.jsonb_typeof(p_description) = 'object' AND p_description <> '{}'::jsonb
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_description) e
                     WHERE e.key NOT IN ('en', 'ar', 'syr', 'ku') OR pg_catalog.jsonb_typeof(e.value) <> 'string'
                        OR pg_catalog.char_length(e.value #>> '{}') NOT BETWEEN 1 AND 120))
$$;
ALTER FUNCTION public.fn_description_ok(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_description_ok(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_description_ok(jsonb) TO fasolya_sync_apply;

-- fn_name_valid(p_name jsonb) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   REQUEST VALIDATION RULE (0193): whether a name the business writes in its languages (a menu section, a product)
--            has exactly the keys en, ar, syr and ku, each a text of at most 120 characters (the most the staff app's name
--            fields take, and the most a product's description line takes). The one place this test is written: create_menu,
--            update_menu, create_product and update_product ask it first and refuse anything else with INVALID_VALUE.
--            Why: before 0193 only the four keys were checked, so a name could carry a fifth key, a number or a list in
--            place of a text, or 100,000 characters, and every menu screen and kitchen ticket would show it.
--            Example: a broken tablet saves {"en": {"x": 1}, …}; the Menu page shows "[object Object]" for that dish.
--            The tables hold it too since 0239 (menu_name_valid_check, product_name_valid_check; SAFE CONSTRAINT RULE: menu
--            and product are synced, so the functions refused the bad value first, in 0193, and only then the tables).
-- INPUTS:    the name
-- OUTPUT:    true when the name is an object of exactly en, ar, syr and ku, each a JSON text of at most 120 characters.
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: create_menu, update_menu, create_product, update_product; the CHECKs menu_name_valid_check and
--            product_name_valid_check.
-- ACCESS:    internal. SET search_path = ''. Run also by fasolya_sync_apply (0373): a CHECK runs its function with the
--            rights of whoever saves the row, and on the cloud a hybrid shop PC's rows are saved by apply_sync_batch as
--            that account. Why: without it every pushed menu or product row failed (permission denied, SYNC_ROW_FAILED),
--            and the shop PC's whole queue stopped behind it. Example: Riva renames "Cola" on her shop PC; the cloud never
--            gets it, nor any bill after it.
-- ERRORS:    none.

CREATE FUNCTION public.fn_name_valid(p_name jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_typeof(p_name) = 'object'
    AND (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_name) k) = ARRAY['ar', 'en', 'ku', 'syr']
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_name) e
                     WHERE pg_catalog.jsonb_typeof(e.value) <> 'string' OR pg_catalog.char_length(e.value #>> '{}') > 120), false)
$$;
ALTER FUNCTION public.fn_name_valid(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_name_valid(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_name_valid(jsonb) TO fasolya_sync_apply;

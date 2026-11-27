-- fn_name_filled(p_name jsonb) RETURNS boolean
--
-- RUNS ON:   both
-- PURPOSE:   NAME FILLED RULE (0123): whether a name the business writes in its languages ({en, ar, syr, ku}: a menu
--            section, a product) says something in at least one of them. The one place this test is written: the
--            functions ask it first (NAME_REQUIRED), and the guard triggers on menu and product ask it for every write.
-- INPUTS:    the name
-- OUTPUT:    true when at least one of en, ar, syr, ku has a character that is not blank (space, tab, new line).
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: create_menu, update_menu, create_product, update_product, fn_menu_guard, fn_product_menu_guard.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_name_filled(p_name jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  -- any character that is not blank (a space, a tab, a new line): a name of only a tab is as empty as no name
  SELECT COALESCE((p_name ->> 'en') ~ '[^[:space:]]', false) OR COALESCE((p_name ->> 'ar') ~ '[^[:space:]]', false)
      OR COALESCE((p_name ->> 'syr') ~ '[^[:space:]]', false) OR COALESCE((p_name ->> 'ku') ~ '[^[:space:]]', false)
$$;
ALTER FUNCTION public.fn_name_filled(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_name_filled(jsonb) FROM PUBLIC;

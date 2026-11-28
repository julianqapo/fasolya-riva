-- set_product_description(p_id_product bigint, p_description jsonb) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The short line under a dish in the customer app's menu ("Lamb, chicken and kofta, with grilled tomato"):
--            written per language by the owner in the Menu page's product window (owner, 2026-11-27). Every language left
--            empty is dropped; all empty clears it. Its own function, apart from update_product, so no app that calls
--            update_product today changes shape (Going back, CLAUDE.md section 2).
-- INPUTS:    the product; {en, ar, syr, ku} (any of them; at most 120 characters each), or NULL to clear
-- OUTPUT:    {"id": the product}
-- TABLES:    product (update), log
-- LOCKS:     business lock and staff row (fn_staff_login); the product FOR UPDATE (LOCK BEFORE READ)
-- CHECKS:    permission 'manage_menu'; the product in this business and not removed (NOT_FOUND); an object with only
--            en, ar, syr, ku as text (INVALID_VALUE); each at most 120 characters (DESCRIPTION_TOO_LONG); the table's
--            CHECK holds the same (product_description_check)
-- CALLED BY: staff app, Menu page (the product window)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, DESCRIPTION_TOO_LONG

CREATE FUNCTION public.set_product_description(p_id_product bigint, p_description jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old jsonb; v_new jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  IF p_description IS NOT NULL AND (pg_catalog.jsonb_typeof(p_description) <> 'object'
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_description) e
                 WHERE e.key NOT IN ('en', 'ar', 'syr', 'ku') OR pg_catalog.jsonb_typeof(e.value) <> 'string')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a description is {en, ar, syr, ku} as text', NULL, NULL);
  END IF;
  -- blank languages are dropped (a description of only spaces is no description); all blank clears it
  SELECT pg_catalog.jsonb_object_agg(e.key, pg_catalog.btrim(e.value)) INTO v_new
    FROM pg_catalog.jsonb_each_text(COALESCE(p_description, '{}'::jsonb)) e WHERE pg_catalog.btrim(e.value) <> '';
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(COALESCE(v_new, '{}'::jsonb)) e WHERE pg_catalog.char_length(e.value) > 120) THEN
    PERFORM public.fn_raise('DESCRIPTION_TOO_LONG', 'a description has at most 120 characters in each language', NULL, NULL);
  END IF;
  SELECT p.description INTO v_old FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id = p_id_product AND NOT p.is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  UPDATE public.product SET description = v_new WHERE id_business = l.o_id_business AND id = p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update',
    pg_catalog.jsonb_build_object('old_value', pg_catalog.jsonb_build_object('description', v_old), 'description', v_new), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_product);
END
$$;
ALTER FUNCTION public.set_product_description(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_description(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_description(bigint, jsonb) TO authenticated;

-- update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
--   p_is_active boolean, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Changes a product: its section, name, whether it is sold now, or removes it (soft delete). Its unit and
--            prepared / finished flag can change only while it has no stock, cost or sale (PRODUCT_LOCKED).
-- INPUTS:    the product; its section, name, unit, prepared flag, sold now, removed (all as they should be now)
-- OUTPUT:    {"id": the row}
-- TABLES:    product (update), menu (read), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    permission 'manage_menu'; product and section in this business (NOT_FOUND); a valid name (INVALID_VALUE); a removed
--            product is never brought back (INVALID_VALUE); PRODUCT_LOCKED (by trigger)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, PRODUCT_LOCKED

CREATE FUNCTION public.update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.product p WHERE p.id_business = l.o_id_business AND p.id = p_id_product FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed product is not brought back; add a new one', 'product', p_id_product);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  UPDATE public.product SET id_menu = p_id_menu, name = p_name, unit = COALESCE(p_unit, unit), is_prepared = COALESCE(p_is_prepared, is_prepared),
         is_active = COALESCE(p_is_active, is_active), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_product;
  v_id := p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) TO authenticated;

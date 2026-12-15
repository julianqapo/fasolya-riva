-- set_low_stock_limit(p_id_product bigint, p_limit numeric) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Sets, changes or clears the number at which a product sold from stock is Low (product.low_stock_limit, 0353), from
--            the Inventory page (LOW STOCK RULE). Example: the owner sets 5 for rice kept in kg; at 5 kg left or
--            below, Inventory marks Rice as Low.
-- INPUTS:    the product; the limit in the product's own unit (only the user knows it, MINIMUM INPUT RULE), or NULL to clear it
-- OUTPUT:    {"id": the product, "low_stock_limit": the limit or null}
-- TABLES:    product (update), log
-- LOCKS:     business lock and staff row (fn_staff_login); the product FOR UPDATE (LOCK BEFORE READ)
-- CHECKS:    permission 'receive_stock', as everything that fills the stock; the product in this business and not removed (NOT_FOUND), not made in the kitchen, which
--            has no stock (PRODUCT_IS_PREPARED); above 0 (NEGATIVE_VALUE); NUMBER LIMIT RULE (fn_check_quantity). The same limit
--            again changes nothing and writes no Log row
-- CALLED BY: staff app, Inventory page (Set limit)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, PRODUCT_IS_PREPARED, NEGATIVE_VALUE, QUANTITY_DECIMALS, NUMBER_TOO_BIG

CREATE FUNCTION public.set_low_stock_limit(p_id_product bigint, p_limit numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old numeric; v_prepared boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_limit IS NOT NULL AND NOT (p_limit > 0 AND p_limit < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the low stock limit must be more than 0', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_limit, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  SELECT low_stock_limit, is_prepared INTO v_old, v_prepared FROM public.product
   WHERE id_business = l.o_id_business AND id = p_id_product AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF v_prepared AND p_limit IS NOT NULL THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  IF v_old IS DISTINCT FROM p_limit THEN
    UPDATE public.product SET low_stock_limit = p_limit WHERE id_business = l.o_id_business AND id = p_id_product;
    PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update', pg_catalog.jsonb_build_object(
      'old_value', pg_catalog.jsonb_build_object('low_stock_limit', v_old), 'low_stock_limit', p_limit), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'low_stock_limit', p_limit);
END
$$;
ALTER FUNCTION public.set_low_stock_limit(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_low_stock_limit(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_low_stock_limit(bigint, numeric) TO authenticated;

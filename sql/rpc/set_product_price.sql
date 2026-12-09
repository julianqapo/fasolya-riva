-- set_product_price(p_id_product bigint, p_price numeric) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Sets a product's current price in the base currency (0 = free). The history row is written by trigger.
--            Lines already on bills keep the price they were sold at.
-- INPUTS:    the product; the price in the base currency, as typed (MONEY IS A NUMBER RULE)
-- OUTPUT:    {"id": the row}
-- TABLES:    product (read), product_price (upsert), log
-- LOCKS:     business lock and staff row; the product's price row FOR UPDATE
-- CHECKS:    permission 'manage_menu'; product in this business (NOT_FOUND); price >= 0 (NEGATIVE_VALUE) and at most 10^15
--            (NUMBER_TOO_BIG, NUMBER LIMIT RULE, 0144)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, NEGATIVE_VALUE, NUMBER_TOO_BIG, AMOUNT_DECIMALS (fn_check_amount)

CREATE FUNCTION public.set_product_price(p_id_product bigint, p_price numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_price IS NULL OR p_price < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a price is 0 or more', 'product', p_id_product); END IF;
  PERFORM public.fn_check_amount(p_price, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM 1 FROM public.product_price WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_price (id_business, id_product, price, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_product, p_price, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_product) DO UPDATE SET price = EXCLUDED.price, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_price', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'price', p_price), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_price(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_price(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_price(bigint, numeric) TO authenticated;

-- set_product_prep_cost(p_id_product bigint, p_cost numeric) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Sets the cost of one unit of a product made in the kitchen (base currency), used as the line cost.
-- INPUTS:    the prepared product; its cost per unit
-- OUTPUT:    {"id": the row}
-- TABLES:    product (read), product_prep (upsert), log
-- LOCKS:     business lock and staff row; the cost row FOR UPDATE
-- CHECKS:    permission 'manage_menu'; a prepared product of this business (NOT_FOUND); cost >= 0 (NEGATIVE_VALUE), at most
--            10^15 (NUMBER_TOO_BIG, NUMBER LIMIT RULE, 0144) and at most 3 digits after the point (AMOUNT_DECIMALS, 0244)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, NEGATIVE_VALUE, NUMBER_TOO_BIG, AMOUNT_DECIMALS

CREATE FUNCTION public.set_product_prep_cost(p_id_product bigint, p_cost numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product AND is_prepared;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('prepared product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_cost IS NULL OR p_cost < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a cost is 0 or more', 'product', p_id_product); END IF;
  PERFORM public.fn_check_amount(p_cost, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM 1 FROM public.product_prep WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_prep (id_business, id_product, cost) VALUES (l.o_id_business, p_id_product, p_cost)
  ON CONFLICT (id_business, id_product) DO UPDATE SET cost = EXCLUDED.cost RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_prep', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'cost', p_cost), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_prep_cost(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_prep_cost(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_prep_cost(bigint, numeric) TO authenticated;

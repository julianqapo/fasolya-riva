-- get_menu(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A business's menu for customers: active products that can be ordered (a price, and a kitchen cost for one made
--            here: fn_sale_reasons, 0306) with their section, name, unit, price and uploaded photos. Never
--            costs or stock numbers.
-- INPUTS:    the business
-- OUTPUT:    [{id, id_menu, section, name, description, unit, price, available, photos}] (description: 0146, the line under the dish)
-- TABLES:    business, menu, product, product_price, product_prep, product_img (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login, or a visitor who is not signed in (anon, 0119: look before signing in, BUSINESS DIRECTORY RULE); the business exists (NOT_FOUND) and is not closed (BUSINESS_CLOSED, 0085: CLOSED BUSINESS RULE)
-- CALLED BY: the customer app, also before the customer signs in
-- ACCESS:    granted to logins (authenticated) and to visitors (anon, 0119). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, BUSINESS_CLOSED

CREATE FUNCTION public.get_menu(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in may look at a business by its link; any signed-in
  -- login must be a customer (a POS staff login or the shop PC is still refused)
  IF COALESCE(auth.jwt() ->> 'role', '') <> 'anon' THEN v_me := public.fn_customer_login(); END IF;
  -- CLOSED BUSINESS RULE (0085): the link of a closed business shows "This business is closed", never its menu
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND closed_at IS NOT NULL) THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;

  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'section', m.name, 'name', p.name, 'description', p.description,
           'unit', p.unit, 'price', pp.price, 'available', p.is_prepared OR p.item_left > 0,
           'photos', (SELECT COALESCE(pg_catalog.jsonb_agg(i.cloud_path ORDER BY i.is_main DESC, i.id), '[]'::jsonb) FROM public.product_img i
                       WHERE i.id_business = p.id_business AND i.id_product = p.id AND i.is_uploaded)) ORDER BY m.id, p.id)
    FROM public.product p JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
    JOIN public.product_price pp ON pp.id_business = p.id_business AND pp.id_product = p.id
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted
     -- a dish made here with no kitchen cost cannot be ordered (COST_MISSING), so it is not shown (0306; owner, 2026-12-13);
     -- one sold out still is, as "Sold out" (available false)
     AND NOT 'no_cost' = ANY(public.fn_sale_reasons(p.id_business, p.id))), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_menu(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_menu(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_menu(bigint) TO authenticated, anon;

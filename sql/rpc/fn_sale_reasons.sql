-- fn_sale_reasons(p_id_business bigint, p_id_product bigint) RETURNS text[]
--
-- RUNS ON:   both
-- PURPOSE:   Why one product cannot be sold now, besides the owner's own choice (is_active): 'no_price' (no product_price
--            row: send_order's PRICE_MISSING), 'no_cost' (made here with no product_prep row: COST_MISSING), 'no_stock'
--            (bought, none left: INSUFFICIENT_STOCK). Empty = it can be sold. The one place the menus ask, so the Bill, the
--            Menu table and the customer menu never disagree with what fn_place_order_line refuses (owner, 2026-12-13: "if
--            a product can't be ordered, it should not appear in the menu"). Example: Ayran is made here with no kitchen
--            cost; the Bill no longer shows it, and Menu lists "No kitchen cost" beside it.
-- INPUTS:    the business and the product (from the calling function's own rows, never from a request)
-- OUTPUT:    the reasons, in this order: no_price, then no_cost or no_stock
-- TABLES:    product, product_price, product_prep (read)
-- LOCKS:     none (a read helper; fn_place_order_line still checks under its own locks)
-- CHECKS:    none: an unknown product answers an empty list, and its callers read only their own business's products
-- CALLED BY: list_menu_products, list_products_on_sale, get_menu, fn_reservation_order_pending_available
-- ACCESS:    granted to nobody; its callers are SECURITY DEFINER functions owned by fasolya_api.
-- ERRORS:    none

CREATE FUNCTION public.fn_sale_reasons(p_id_business bigint, p_id_product bigint)
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT pg_catalog.array_remove(ARRAY[
           CASE WHEN NOT EXISTS (SELECT 1 FROM public.product_price pr WHERE pr.id_business = p.id_business AND pr.id_product = p.id) THEN 'no_price' END,
           CASE WHEN p.is_prepared AND NOT EXISTS (SELECT 1 FROM public.product_prep pp WHERE pp.id_business = p.id_business AND pp.id_product = p.id) THEN 'no_cost'
                WHEN NOT p.is_prepared AND p.item_left <= 0 THEN 'no_stock' END], NULL)
    FROM public.product p WHERE p.id_business = p_id_business AND p.id = p_id_product
  UNION ALL SELECT '{}'::text[]
  LIMIT 1
$$;
ALTER FUNCTION public.fn_sale_reasons(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sale_reasons(bigint, bigint) FROM PUBLIC;

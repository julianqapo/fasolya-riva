-- list_my_visits(p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer app's History: every closed bill the customer was on, newest first, with its place, when it
--            closed, how they ordered (at a table, takeaway, delivery), each dish with its price, and the total (owner,
--            2026-11-27: "a page for history, so they can see the places they visited and what they have ordered"). A bill
--            counts when the customer sat at it (join_table), ordered on it from the app (reservation_order.id_customer),
--            or it is their app takeaway or delivery (customer_order_tracking). Only this account's (since it was opened,
--            0082), never another customer's. 20 a page.
-- INPUTS:    p_offset  how many visits to skip (0 for the first page; 0 to 10,000)
-- OUTPUT:    {"visits": [{id_business, slug, name, currency, id_reservation, closed_at, order_type, place, final_total,
--             lines: [{product, quantity, price}]}], "has_more": bool}
-- TABLES:    join_table, reservation, reservation_order, customer_order_tracking, product, place, business, currency (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (fn_customer_login); an offset of 0 to 10,000 (INVALID_VALUE)
-- CALLED BY: customer app, History
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE). Never costs or profit (price_buy, profit): only what the customer paid.
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.list_my_visits(p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz; v_out jsonb;
BEGIN
  v_me := public.fn_customer_login();
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 10000 THEN PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 10,000', NULL, NULL); END IF;
  v_since := public.fn_rls_customer_since();

  WITH mine AS (   -- every bill this customer was on, once
    SELECT id_business, id_reservation FROM public.join_table WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.reservation_order WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.customer_order_tracking WHERE id_customer = v_me
  ), closed AS (
    SELECT r.*, pg_catalog.row_number() OVER (ORDER BY r.discharged_at DESC, r.id_business, r.id) AS n
      FROM mine m JOIN public.reservation r ON r.id_business = m.id_business AND r.id = m.id_reservation
     WHERE r.is_discharged AND r.created_at >= v_since
  )
  SELECT pg_catalog.jsonb_build_object(
    'visits', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base),
       'id_reservation', v.id, 'closed_at', v.discharged_at, 'order_type', v.order_type, 'final_total', v.final_total,
       'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = v.id_business AND pl.id = v.id_place),
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell))
          FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = v.id_business AND id_reservation = v.id AND NOT is_deleted GROUP BY id_product, price_sell) x
          JOIN public.product p ON p.id_business = v.id_business AND p.id = x.id_product), '[]'::jsonb)) ORDER BY v.n)
       FROM closed v JOIN public.business b ON b.id = v.id_business WHERE v.n > p_offset AND v.n <= p_offset + 20), '[]'::jsonb),
    'has_more', EXISTS (SELECT 1 FROM closed WHERE n > p_offset + 20))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_my_visits(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_visits(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_visits(integer) TO authenticated;

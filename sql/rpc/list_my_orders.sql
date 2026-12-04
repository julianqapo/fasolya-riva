-- list_my_orders() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer's own app orders: waiting ones (and why one was rejected or expired) and approved delivery / takeaway
--            orders with their current step.
--            Only the current customer account's: an account opened again after deletion starts empty (0082).
-- INPUTS:    none
-- OUTPUT:    {waiting: [{id_business, order_group, id, id_product, product, quantity, price_shown, note, order_type, status,
--                       rejected_reason, is_gift_wish, gifted, gifter_table, created_at}],
--            (gifted: someone gave the wish, waiting for staff or approved; gifter_table: the giver's table, "A5" (0216), null
--             when their bill has no table. The table only, never who: GIFT WISH RULE step 4, 0152)
--             tracking: [{id_business, id, id_reservation, order_group, order_type, status, created_at, final_total, lines: [{product,
--                        quantity, price, note}]}],
--             (order_group: the waiting order it was, so the app keeps showing the same order once the place accepts it; null
--              when the bill did not start as an app order; 0215)
--             (a dish with two notes, or with and without one, is two lines: "2 Burger" and "1 Burger, no onions"; 0189)
--             businesses: [{id, slug, name, currency}]}   (product names, prices, lines and places: 0147, for the Orders page)
-- TABLES:    reservation_order_pending, customer_order_tracking, reservation (read: a delivery counts from its bill's time),
--            reservation_order, product, business, currency (read: the dishes, prices and places shown), place (read: a gift's
--            giver's table, 0152)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.list_my_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  v_since := public.fn_rls_customer_since();   -- only this account's (0082)

  RETURN pg_catalog.jsonb_build_object(
    'waiting', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', o.id_business, 'order_group', o.order_group, 'id', o.id,
       'id_product', o.id_product, 'quantity', o.quantity, 'status', o.status, 'rejected_reason', o.rejected_reason, 'is_gift_wish', o.is_gift_wish,
       'product', p.name, 'price_shown', o.price_shown, 'note', o.note, 'order_type', o.order_type, 'created_at', o.created_at,
       'gifted', o.id_customer_gifter IS NOT NULL, 'gifter_table', COALESCE(gp.characters, '') || gp.number) ORDER BY o.id DESC)
       FROM public.reservation_order_pending o
       LEFT JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
       -- the giver's table (0152): their bill, then its place, both of this business
       LEFT JOIN public.reservation gr ON gr.id_business = o.id_business AND gr.id = o.id_reservation_gifter
       LEFT JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
       WHERE o.id_customer = v_me AND o.created_at > pg_catalog.now() - interval '30 days' AND o.created_at >= v_since), '[]'::jsonb),
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status, 'id_reservation', t.id_reservation, 'created_at', r.created_at, 'final_total', r.final_total,
       -- the waiting order it was (0215): the app follows one order through its approval by it. Only the customer's own.
       'order_group', (SELECT w.order_group FROM public.reservation_order x
                         JOIN public.reservation_order_pending w ON w.id_business = x.id_business AND w.id = x.id_reservation_order_pending
                        WHERE x.id_business = r.id_business AND x.id_reservation = r.id AND w.id_customer = v_me ORDER BY x.id LIMIT 1),
       -- each dish with its note for the kitchen (0189): the customer still sees "no onions" once the place accepted the order
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell, 'note', x.note))
          FROM (SELECT id_product, price_sell, note, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted GROUP BY id_product, price_sell, note) x
          JOIN public.product p ON p.id_business = r.id_business AND p.id = x.id_product), '[]'::jsonb)) ORDER BY t.id DESC)
       FROM public.customer_order_tracking t
       JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
      WHERE t.id_customer = v_me AND r.created_at >= v_since), '[]'::jsonb),
    -- every place these orders are at, once: its link, name and base currency (0147), so the app shows "Riva · Preparing"
    'businesses', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base)))
       FROM public.business b WHERE b.id IN (
         SELECT id_business FROM public.reservation_order_pending WHERE id_customer = v_me AND created_at > pg_catalog.now() - interval '30 days' AND created_at >= v_since
         UNION SELECT t.id_business FROM public.customer_order_tracking t JOIN public.reservation r ON r.id_business = t.id_business AND r.id = t.id_reservation
                WHERE t.id_customer = v_me AND r.created_at >= v_since)), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.list_my_orders() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_orders() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_orders() TO authenticated;

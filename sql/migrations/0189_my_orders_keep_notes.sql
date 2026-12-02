-- 0189_my_orders_keep_notes
--
-- RUNS ON: cloud
-- WHAT:    list_my_orders gives each dish of an accepted takeaway or delivery its note for the kitchen ("no onions"), as it
--          already did for an order still waiting.
-- WHY:     The customer app lets a customer write a note on each dish. While the order waited, Orders showed it; once the
--          place accepted it, the dishes were read from the bill without notes, so the note vanished from the customer's
--          screen. Example: Sara writes "no onions" on her burger; after Riva accepts it she sees only "1 Burger" and fears
--          the kitchen never got it (it did: the kitchen screen and the ticket show it).
-- SAFE:    A read of the customer's own bill lines only, filtered by business as before; the note was already shown to
--          the same customer while the order waited.
-- MATCHES: sql/rpc/list_my_orders.sql

-- sql/rpc/list_my_orders.sql
CREATE OR REPLACE FUNCTION public.list_my_orders()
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
       'gifted', o.id_customer_gifter IS NOT NULL, 'gifter_table', gp.number) ORDER BY o.id DESC)
       FROM public.reservation_order_pending o
       LEFT JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
       -- the giver's table (0152): their bill, then its place, both of this business
       LEFT JOIN public.reservation gr ON gr.id_business = o.id_business AND gr.id = o.id_reservation_gifter
       LEFT JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
       WHERE o.id_customer = v_me AND o.created_at > pg_catalog.now() - interval '30 days' AND o.created_at >= v_since), '[]'::jsonb),
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status, 'id_reservation', t.id_reservation, 'created_at', r.created_at, 'final_total', r.final_total,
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

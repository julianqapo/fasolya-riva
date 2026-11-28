-- 0147_customer_reads
--
-- RUNS ON: cloud
-- WHAT:    What the customer app's screens show, read in one call each (the app is built exactly as designed, Fresh):
--          - get_business also gives the base currency (prices show with their currency and decimals: CURRENCY RULE);
--          - get_menu also gives each dish's description (0146);
--          - get_my_bill also gives the table's name, when the customer sat down and when they asked for the bill;
--          - list_my_orders also gives each line's dish and price, each approved order's lines and total, and the places;
--          - get_my_seat (new): where the customer sits now, at any business ("You're at Riva · Table 5");
--          - list_my_visits (new): every closed bill the customer was on, with its dishes and total (History).
-- WHY:     Owner's decisions, 2026-11-27: build the customer app exactly as designed, and History shows full past bills.
--          Example: Lana opens History, taps Adam Grill and sees Saturday's 2 Chicken tikka, Fattoush and 2 Lemon mint,
--          32,000 IQD, with Order again.
-- SAFE:    Reads only. Four functions keep their inputs and only return more fields; two are new. Nothing a customer could
--          not see before about other people: only their own bills and the places' public names and currencies.
-- MATCHES: sql/rpc/get_business.sql, sql/rpc/get_menu.sql, sql/rpc/get_my_bill.sql, sql/rpc/list_my_orders.sql,
--          sql/rpc/get_my_seat.sql, sql/rpc/list_my_visits.sql

-- sql/rpc/get_business.sql
CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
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

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false),
                                            'location', public.fn_business_location_json(b.id),
                                            'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places) FROM public.currency c WHERE c.id_business = b.id AND c.is_base))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated, anon;

-- sql/rpc/get_menu.sql
CREATE OR REPLACE FUNCTION public.get_menu(p_id_business bigint)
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
   WHERE p.id_business = p_id_business AND p.is_active AND NOT p.is_deleted), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.get_menu(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_menu(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_menu(bigint) TO authenticated, anon;

-- sql/rpc/get_my_bill.sql
CREATE OR REPLACE FUNCTION public.get_my_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_since timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation, j.created_at INTO v_join, v_bill, v_since FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN RETURN NULL; END IF;
  RETURN (SELECT pg_catalog.jsonb_build_object('id_reservation', r.id, 'join_token', r.join_token, 'total', r.total, 'final_total', r.final_total,
           'paid', r.paid, 'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = r.id_business AND pl.id = r.id_place),
           'since', v_since, 'bill_requested_at', r.bill_requested_at, 'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell)) FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
             WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted GROUP BY id_product, price_sell) x), '[]'::jsonb))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;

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
       'product', p.name, 'price_shown', o.price_shown, 'note', o.note, 'order_type', o.order_type, 'created_at', o.created_at) ORDER BY o.id DESC)
       FROM public.reservation_order_pending o
       LEFT JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
       WHERE o.id_customer = v_me AND o.created_at > pg_catalog.now() - interval '30 days' AND o.created_at >= v_since), '[]'::jsonb),
    'tracking', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', t.id_business, 'id', t.id, 'order_type', t.order_type,
       'status', t.status, 'id_reservation', t.id_reservation, 'created_at', r.created_at, 'final_total', r.final_total,
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell))
          FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted GROUP BY id_product, price_sell) x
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

-- sql/rpc/get_my_seat.sql
CREATE FUNCTION public.get_my_seat()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name, 'type', bt.name,
            'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = r.id_business AND pl.id = r.id_place),
            'since', j.created_at)
     FROM public.join_table j
     JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
     JOIN public.business b ON b.id = j.id_business
     JOIN public.business_type bt ON bt.id = b.id_business_type
    WHERE j.id_customer = v_me AND NOT j.is_discharged
    ORDER BY j.created_at DESC LIMIT 1);
END
$$;
ALTER FUNCTION public.get_my_seat() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_seat() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_seat() TO authenticated;

-- sql/rpc/list_my_visits.sql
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

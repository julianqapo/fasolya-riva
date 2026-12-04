-- 0216_customer_table_letters
--
-- RUNS ON: cloud
-- WHAT:    list_people_here, list_my_chats, list_gift_wishes and list_my_orders give a table's full name, its letters and its
--          number ("A5"), as get_my_seat, get_my_bill and list_my_visits already do.
-- WHY:     Two tables may share a number and differ only by their letters (PLACE NUMBER RULE), and these four gave the number
--          alone. Example: Sara at B5 wishes for a dessert; Lana at A5 read "Sara · table 5", her own table's number.
-- SAFE:    Same inputs and fields; table_number and gifter_table were numbers and are now text, which the apps already read as text.
-- MATCHES: sql/rpc/list_people_here.sql, list_my_chats.sql, list_gift_wishes.sql, list_my_orders.sql

-- sql/rpc/list_people_here.sql
CREATE OR REPLACE FUNCTION public.list_people_here(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join_table', j.id, 'nickname', c.nickname, 'table_number', COALESCE(pl.characters, '') || pl.number)
           ORDER BY pl.number, pl.characters, j.id)
    FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
                           AND c.enable_chat   -- 0153: chat turned off = not listed
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE j.id_business = p_id_business AND NOT j.is_discharged AND j.id_customer <> v_me
     AND NOT EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = j.id_customer)
                                                         OR (b.id_customer_blocker = j.id_customer AND b.id_customer_blocked = v_me))), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_people_here(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_people_here(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_people_here(bigint) TO authenticated;

-- sql/rpc/list_my_chats.sql
CREATE OR REPLACE FUNCTION public.list_my_chats(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;
  SELECT j.id_reservation INTO v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', ch.id, 'status', ch.status,
           'asked_by_me', ch.id_customer_requester = v_me, 'id_join_table', j.id, 'nickname', c.nickname, 'table_number', COALESCE(pl.characters, '') || pl.number,
           'created_at', ch.created_at) ORDER BY ch.id DESC)
    FROM public.customer_chat ch
    -- the other person, only while they still sit here (a chat ends when either leaves) and still have a nickname
    JOIN public.join_table j ON j.id_business = ch.id_business AND NOT j.is_discharged
     AND j.id_customer = CASE WHEN ch.id_customer_requester = v_me THEN ch.id_customer_receiver ELSE ch.id_customer_requester END
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE ch.id_business = p_id_business AND v_me IN (ch.id_customer_requester, ch.id_customer_receiver)), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_chats(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_chats(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_chats(bigint) TO authenticated;

-- sql/rpc/list_gift_wishes.sql
CREATE OR REPLACE FUNCTION public.list_gift_wishes(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', w.id, 'nickname', c.nickname, 'id_product', w.id_product,
           'table_number', COALESCE(pl.characters, '') || pl.number) ORDER BY w.id)
    FROM public.reservation_order_pending w
    JOIN public.customer c ON c.id = w.id_customer
    JOIN public.reservation r ON r.id_business = w.id_business AND r.id = w.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE w.id_business = p_id_business AND w.is_gift_wish AND w.status = 'pending' AND w.id_customer_gifter IS NULL
     AND w.id_reservation <> v_bill), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_gift_wishes(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_gift_wishes(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_gift_wishes(bigint) TO authenticated;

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

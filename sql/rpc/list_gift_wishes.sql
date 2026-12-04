-- list_gift_wishes(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The open wishes in the restaurant a seated customer may gift: only the wish, the wisher's nickname, the item and the
--            table ("A5": its letters and number, 0216), never anyone's id (customers stay anonymous). Not the caller's own table.
-- INPUTS:    the business
-- OUTPUT:    [{id, nickname, id_product, table_number}]
-- TABLES:    join_table, reservation_order_pending, customer, reservation, place (read)
-- LOCKS:     none (a read)
-- CHECKS:    seated here (NOT_SEATED)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_SEATED

CREATE FUNCTION public.list_gift_wishes(p_id_business bigint)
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

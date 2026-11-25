-- open_bill(p_request_key uuid, p_id_place bigint, p_order_type public.order_type) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Opens a bill for a table, room or counter spot, or with no place (takeaway, a shop checkout).
--            If the place already has an open bill, returns that one (two waiters opening table 5 at the
--            same moment land on one bill). Delivery bills come only from approved app orders. "Try again" with the same
--            request key returns the first bill and opens nothing (REQUEST KEY RULE, 0106): without it, a lost reply
--            opened a second takeaway bill.
-- INPUTS:    the tap's request key; the place, or NULL; how the customer receives it ('on_site' or 'takeaway')
-- OUTPUT:    {"id_reservation": the bill}
-- TABLES:    request_key (insert), place (read), reservation (insert or read), log (insert)
-- LOCKS:     business lock and staff row; the request key's UNIQUE rule; the one-open-bill-per-place UNIQUE rule (INSERT … ON CONFLICT DO NOTHING)
-- CHECKS:    permission 'take_orders'; a place in this business (NOT_FOUND), not removed or not available
--            (PLACE_UNAVAILABLE); 'delivery' refused (ORDER_TYPE_NOT_ALLOWED); takeaway has no place
-- CALLED BY: floor, rooms and checkout screens
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_MISSING, REQUEST_KEY_REUSED, NOT_FOUND, PLACE_UNAVAILABLE, ORDER_TYPE_NOT_ALLOWED

CREATE FUNCTION public.open_bill(p_request_key uuid, p_id_place bigint, p_order_type public.order_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_place public.place%ROWTYPE; v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'open_bill',
    pg_catalog.jsonb_build_object('p', p_id_place, 't', p_order_type));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_order_type IS NULL OR p_order_type = 'delivery' OR (p_order_type = 'takeaway' AND p_id_place IS NOT NULL) THEN
    PERFORM public.fn_raise('ORDER_TYPE_NOT_ALLOWED', 'staff open on-site or takeaway bills; a takeaway has no place', 'reservation', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    SELECT * INTO v_place FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place FOR SHARE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place);
    END IF;
    IF v_place.is_deleted OR v_place.status = 'not_available' THEN
      PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s cannot be used', p_id_place), 'place', p_id_place);
    END IF;
    INSERT INTO public.reservation (id_business, order_type, id_place) VALUES (l.o_id_business, p_order_type, p_id_place)
    ON CONFLICT (id_business, id_place) WHERE NOT is_discharged AND id_place IS NOT NULL DO NOTHING
    RETURNING id INTO v_bill;
    IF v_bill IS NULL THEN
      SELECT id INTO v_bill FROM public.reservation
       WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged;
      RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
        pg_catalog.jsonb_build_object('id_reservation', v_bill, 'already_open', true));
    END IF;
  ELSE
    INSERT INTO public.reservation (id_business, order_type) VALUES (l.o_id_business, p_order_type) RETURNING id INTO v_bill;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', v_bill, 'insert',
    pg_catalog.jsonb_build_object('id_place', p_id_place, 'order_type', p_order_type), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_reservation', v_bill, 'already_open', false));
END
$$;
ALTER FUNCTION public.open_bill(uuid, bigint, public.order_type) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.open_bill(uuid, bigint, public.order_type) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.open_bill(uuid, bigint, public.order_type) TO authenticated;

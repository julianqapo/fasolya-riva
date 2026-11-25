-- place_order_line(p_request_key uuid, p_id_reservation bigint, p_id_product bigint, p_quantity numeric,
--   p_note text DEFAULT NULL, p_customer_number integer DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Staff add a product to a bill. Price and cost come from the database (LINE PRICE RULE).
-- INPUTS:    p_request_key the tap's key (REQUEST KEY RULE); the bill; the product; how many; a note ("no onion",
--            "to go"); which person at the table (to split the bill later)
-- OUTPUT:    {"id_reservation_order": the parent line}
-- TABLES:    see fn_place_order_line; log (insert)
-- LOCKS:     business lock and staff row (fn_staff_login), request_key, then as fn_place_order_line
-- CHECKS:    permission 'take_orders'; a note of at most 500 characters (INVALID_VALUE, INPUT SIZE RULE, 0099; the table
--            holds it too, 0100); everything fn_place_order_line checks
-- CALLED BY: order screens
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, INVALID_VALUE, and those of fn_place_order_line

CREATE FUNCTION public.place_order_line(p_request_key uuid, p_id_reservation bigint, p_id_product bigint, p_quantity numeric,
  p_note text DEFAULT NULL, p_customer_number integer DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_line bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'place_order_line',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'p', p_id_product, 'q', p_quantity, 'n', p_note, 'c', p_customer_number));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- INPUT SIZE RULE (0099): a line's note goes on the kitchen ticket, so it has the same limit as an app order's note
  IF pg_catalog.char_length(p_note) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a note has at most 500 characters', 'reservation', p_id_reservation);
  END IF;
  v_line := public.fn_place_order_line(l.o_id_business, l.o_id_staff, p_id_reservation, p_id_product, p_quantity, p_note,
    p_customer_number, NULL, NULL, NULL);
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', v_line, 'insert',
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'id_product', p_id_product, 'quantity', p_quantity), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_reservation_order', v_line));
END
$$;
ALTER FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer) TO authenticated;

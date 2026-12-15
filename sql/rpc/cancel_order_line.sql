-- cancel_order_line(p_id_reservation_order bigint, p_is_wasted boolean, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cancels one line (its split children with it): "put back" returns the stock, "wasted" keeps it out
--            as damage (WASTED LINE RULE). The bill's totals follow by trigger. Only on an open bill: a closed bill is
--            refused at once (BILL_CLOSED, CLOSED BILL RULE); an item of a closed bill comes back only through return_items.
-- INPUTS:    the parent line; true = wasted (opened, cooked, served), false = put back in stock; p_request_key (REQUEST KEY
--            RULE, 0251): "Try again" after a lost reply returns the first result instead of LINE_ALREADY_CANCELLED; the same
--            key with the other choice (wasted or put back) is REQUEST_KEY_REUSED. Example: on slow Wi-Fi a waiter cancels table
--            4's burger, the reply is lost, and Try again said "cancelled on another device". Last and with a default, so an
--            app on the version before (no key) still cancels as before (Going back).
-- OUTPUT:    {"id_reservation_order": the line}
-- TABLES:    request_key, reservation (lock), reservation_order (update), log (insert)
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE; the line by compare-and-set (… AND is_deleted = false)
-- CHECKS:    permission 'cancel_order_line'; the line is in this business (NOT_FOUND), its bill open (BILL_CLOSED, CLOSED
--            BILL RULE) and the line still active
--            (LINE_ALREADY_CANCELLED); a split child is refused (SPLIT_CHILD, by trigger)
-- CALLED BY: bill screen (cancel_online_order and return_items cancel their lines themselves, through the same trigger)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0251); without a key a second cancel finds the line cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, LINE_ALREADY_CANCELLED, SPLIT_CHILD, BILL_CLOSED, REQUEST_KEY_REUSED,
--            PRODUCT_REMOVED (stock going back on a removed product, by trigger: REMOVED PRODUCT RULE, 0346)

CREATE FUNCTION public.cancel_order_line(p_id_reservation_order bigint, p_is_wasted boolean, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_bill bigint; v_closed boolean; v_prev jsonb; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_order_line');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_order_line',
      pg_catalog.jsonb_build_object('t', p_id_reservation_order, 'w', COALESCE(p_is_wasted, false)));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
  SELECT id_reservation INTO v_bill FROM public.reservation_order WHERE id_business = l.o_id_business AND id = p_id_reservation_order;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('order line %s not found', p_id_reservation_order), 'reservation_order', p_id_reservation_order);
  END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  -- CLOSED BILL RULE (0089): a closed bill never changes; an item comes back only through return_items. Checked here
  -- too, not only by the balance check: a free line, or a bill at 0, would keep the total and slip through.
  IF v_closed THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is closed: return the item instead', v_bill), 'reservation_order', p_id_reservation_order);
  END IF;
  UPDATE public.reservation_order
     SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_reservation_order AND is_deleted = false;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('LINE_ALREADY_CANCELLED', pg_catalog.format('order line %s is already cancelled', p_id_reservation_order),
      'reservation_order', p_id_reservation_order);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', p_id_reservation_order, 'update',
    pg_catalog.jsonb_build_object('is_deleted', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true),
                                  'is_wasted', COALESCE(p_is_wasted, false)), l.o_id_staff, NULL);
  v_out := pg_catalog.jsonb_build_object('id_reservation_order', p_id_reservation_order);
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.cancel_order_line(bigint, boolean, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_order_line(bigint, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_order_line(bigint, boolean, uuid) TO authenticated;

-- approve_online_order(p_id_business bigint, p_id_staff bigint, p_lines jsonb, p_order_type public.order_type,
--   p_id_customer uuid, p_id_reservation bigint, p_delivery_phone text, p_delivery_address text,
--   p_id_reservation_gift_receiver bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Puts ONE whole app order (one checkout) on ONE bill in one transaction: reuses the bill when a line of it
--            is already on one (a retry after the cloud status update failed); otherwise uses the given bill (an
--            on-site customer who joined a table, or the gifter's bill for a gift) or creates the bill, with its
--            tracking row and first step 'preparing' for delivery / takeaway. Each line goes through the one sale
--            logic, in pending-id order. Never reads a cloud-only table: every value is an input.
-- INPUTS:    the business and the approving staff member (from the server that read the order, WHO MAY CALL IT); the lines
--            [{id_pending, id_product, quantity, note}]; the order type, customer, bill, delivery phone and address,
--            and for a gift the wisher's bill, all read by the server from the pending rows
-- OUTPUT:    {"id_reservation": the bill, "approved": [pending ids now on the bill]}
-- TABLES:    reservation, customer_order_tracking, order_status (insert), and those of fn_place_order_line
-- LOCKS:     the business lock (fn_block_on_lockdown); the approving staff row FOR SHARE; then as fn_place_order_line
-- CHECKS:    the approver is an active staff member with 'online_orders' (NO_PERMISSION); lines given (INVALID_VALUE);
--            everything fn_place_order_line checks
-- CALLED BY: approve_online_order_cloud (cloud mode); the local server's own role, right after reading the order from the cloud (hybrid)
-- ACCESS:    internal, never granted. SET search_path = ''. Never granted to logins: a waiter calling it could put any customer, bill or address on a bill.
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, and those of fn_place_order_line

CREATE FUNCTION public.approve_online_order(p_id_business bigint, p_id_staff bigint, p_lines jsonb, p_order_type public.order_type,
  p_id_customer uuid, p_id_reservation bigint, p_delivery_phone text, p_delivery_address text,
  p_id_reservation_gift_receiver bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_track bigint; ln jsonb; v_ids jsonb := '[]'::jsonb;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  PERFORM 1 FROM public.staff WHERE id_business = p_id_business AND id = p_id_staff AND is_active AND NOT is_deleted FOR SHARE;
  IF NOT FOUND OR NOT public.fn_has_permission(p_id_business, p_id_staff, 'online_orders') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission online_orders needed', 'staff', p_id_staff);
  END IF;
  IF p_lines IS NULL OR pg_catalog.jsonb_array_length(p_lines) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'no lines to approve', NULL, NULL);
  END IF;
  SELECT ro.id_reservation INTO v_bill FROM public.reservation_order ro
   WHERE ro.id_business = p_id_business
     AND ro.id_reservation_order_pending IN (SELECT (x ->> 'id_pending')::bigint FROM pg_catalog.jsonb_array_elements(p_lines) x)
   LIMIT 1;
  IF v_bill IS NULL THEN
    IF p_id_reservation IS NOT NULL THEN
      v_bill := p_id_reservation;
    ELSE
      INSERT INTO public.reservation (id_business, order_type) VALUES (p_id_business, p_order_type) RETURNING id INTO v_bill;
      IF p_order_type IN ('delivery', 'takeaway') THEN
        INSERT INTO public.customer_order_tracking (id_business, id_reservation, order_type, id_customer, delivery_phone, delivery_address)
        VALUES (p_id_business, v_bill, p_order_type, p_id_customer, p_delivery_phone, p_delivery_address) RETURNING id INTO v_track;
        INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (p_id_business, v_track, 'preparing');
      END IF;
    END IF;
  END IF;
  FOR ln IN SELECT x FROM pg_catalog.jsonb_array_elements(p_lines) x ORDER BY (x ->> 'id_pending')::bigint LOOP
    PERFORM public.fn_place_order_line(p_id_business, p_id_staff, v_bill, (ln ->> 'id_product')::bigint, (ln ->> 'quantity')::numeric,
      ln ->> 'note', NULL, (ln ->> 'id_pending')::bigint, p_id_customer, p_id_reservation_gift_receiver);
    v_ids := v_ids || pg_catalog.to_jsonb((ln ->> 'id_pending')::bigint);
  END LOOP;
  PERFORM public.fn_log(p_id_business, 'reservation', v_bill, 'update', pg_catalog.jsonb_build_object('approved_online_order', v_ids), p_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_reservation', v_bill, 'approved', v_ids);
END
$$;
ALTER FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order(bigint, bigint, jsonb, public.order_type, uuid, bigint, text, text, bigint) FROM PUBLIC;

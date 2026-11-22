-- 0019_money_booking_order_correction_functions
--
-- RUNS ON: both
-- WHAT:    Expenses and cash in / out (and their cancels), bookings and deposit bills, the steps of a
--          delivery or takeaway order and cancelling one, the kitchen's "ready" mark, and the corrections
--          that change a closed bill: MONEY BACK, forgiving a debt, a refund, returned items, correcting a
--          payment.
-- WHY:     CORRECTIONS (CLOSED BILL BALANCE RULE): a mistake found after closing is fixed with both sides of
--          the bill in one call, never with fake rows. MISSING FUNCTION RULE for the rest.
-- MATCHES: sql/rpc/<name>.sql for each function below.

-- rpc/record_expenditure.sql
CREATE FUNCTION public.record_expenditure(p_request_key uuid, p_id_expenditure_type bigint, p_amount bigint, p_id_currency bigint,
  p_payment_method public.payment_method, p_id_staff_receiver bigint DEFAULT NULL, p_recipient_name text DEFAULT NULL,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_expenditure', pg_catalog.jsonb_build_object('t', p_id_expenditure_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'r', p_id_staff_receiver, 'n', p_recipient_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  PERFORM 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND id = p_id_expenditure_type AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'expenditure', NULL); END IF;
  IF p_payment_method IS NULL OR (p_id_staff_receiver IS NULL AND NULLIF(pg_catalog.btrim(p_recipient_name), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how it was paid and who got the money', 'expenditure', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  IF p_id_staff_receiver IS NOT NULL THEN
    PERFORM 1 FROM public.staff WHERE id_business = l.o_id_business AND id = p_id_staff_receiver;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff_receiver); END IF;
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, id_staff_receiver, recipient_name, note)
  VALUES (l.o_id_business, p_id_expenditure_type, p_id_currency, 1, p_amount, 0, p_payment_method, l.o_id_staff, p_id_staff_receiver,
    NULLIF(pg_catalog.btrim(p_recipient_name), ''), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'type', p_id_expenditure_type), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_expenditure(uuid, bigint, bigint, bigint, public.payment_method, bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_expenditure(uuid, bigint, bigint, bigint, public.payment_method, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_expenditure(uuid, bigint, bigint, bigint, public.payment_method, bigint, text, text) TO authenticated;

-- rpc/cancel_expenditure.sql
CREATE FUNCTION public.cancel_expenditure(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_expense');

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.expenditure o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'expenditure', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'expenditure', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'expenditure', p_id);
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, recipient_name, id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_expenditure_type')::bigint, (v_old ->> 'id_currency')::bigint, 1, -(v_old ->> 'amount')::bigint, 0,
    (v_old ->> 'payment_method')::public.payment_method, (v_old ->> 'id_staff')::bigint, 'x', p_id, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_expenditure(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_expenditure(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_expenditure(bigint, text) TO authenticated;

-- rpc/record_add_take_money.sql
CREATE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount bigint, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money', pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_amount IS NULL OR p_amount = 0 OR (COALESCE(p_is_tip_payout, false) AND p_amount > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an amount that is not 0; handing out tips takes money out', 'add_take_money', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, note)
  VALUES (l.o_id_business, p_id_currency, 1, l.o_id_staff, p_amount, 0, COALESCE(p_is_tip_payout, false), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'is_tip_payout', p_is_tip_payout), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_add_take_money(uuid, bigint, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, bigint, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, bigint, bigint, boolean, text) TO authenticated;

-- rpc/cancel_add_take_money.sql
CREATE FUNCTION public.cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_cash_drawer');

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.add_take_money o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'add_take_money', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'add_take_money', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'add_take_money', p_id);
  END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency,
    id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_currency')::bigint, 1, (v_old ->> 'id_staff')::bigint, -(v_old ->> 'amount')::bigint, 0, p_id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_add_take_money(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_add_take_money(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_add_take_money(bigint, text) TO authenticated;

-- rpc/create_booking.sql
CREATE FUNCTION public.create_booking(p_request_key uuid, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
  p_booker_name text, p_booker_phone text, p_departure_at timestamptz DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_booking', pg_catalog.jsonb_build_object('p', p_id_place, 'f', p_booked_for, 'c', p_people_count, 'n', p_booker_name, 'ph', p_booker_phone, 'd', p_departure_at));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_booked_for IS NULL OR (p_people_count IS NOT NULL AND p_people_count <= 0)
     OR (p_departure_at IS NOT NULL AND p_departure_at <= p_booked_for)
     OR (NULLIF(pg_catalog.btrim(p_booker_name), '') IS NULL AND NULLIF(pg_catalog.btrim(p_booker_phone), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a name or phone, more than 0 people, departure after arrival', 'booking', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'place not found', 'place', p_id_place); END IF;
  END IF;
  INSERT INTO public.booking (id_business, id_place, booker_name, booker_phone, booked_for, people_count, departure_at, id_staff, note)
  VALUES (l.o_id_business, p_id_place, NULLIF(pg_catalog.btrim(p_booker_name), ''), NULLIF(pg_catalog.btrim(p_booker_phone), ''), p_booked_for,
    p_people_count, p_departure_at, l.o_id_staff, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'insert', pg_catalog.jsonb_build_object('id_place', p_id_place, 'booked_for', p_booked_for), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_booking(uuid, bigint, timestamptz, integer, text, text, timestamptz, text) TO authenticated;

-- rpc/update_booking.sql
CREATE FUNCTION public.update_booking(p_id_booking bigint, p_id_place bigint, p_booked_for timestamptz, p_people_count integer,
  p_booker_name text, p_booker_phone text, p_departure_at timestamptz, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  IF p_booked_for IS NULL OR (p_people_count IS NOT NULL AND p_people_count <= 0)
     OR (p_departure_at IS NOT NULL AND p_departure_at <= p_booked_for)
     OR (NULLIF(pg_catalog.btrim(p_booker_name), '') IS NULL AND NULLIF(pg_catalog.btrim(p_booker_phone), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a name or phone, more than 0 people, departure after arrival', 'booking', NULL);
  END IF;
  IF p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'place not found', 'place', p_id_place); END IF;
  END IF;
  UPDATE public.booking SET id_place = p_id_place, booked_for = p_booked_for, people_count = p_people_count,
         booker_name = CASE WHEN id_customer IS NULL THEN NULLIF(pg_catalog.btrim(p_booker_name), '') END,
         booker_phone = CASE WHEN id_customer IS NULL THEN NULLIF(pg_catalog.btrim(p_booker_phone), '') END,
         departure_at = p_departure_at, note = p_note, id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking;
    IF FOUND THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
    PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('id_place', p_id_place, 'booked_for', p_booked_for), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_booking(bigint, bigint, timestamptz, integer, text, text, timestamptz, text) TO authenticated;

-- rpc/open_booking_bill.sql
CREATE FUNCTION public.open_booking_bill(p_id_booking bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  SELECT pg_catalog.to_jsonb(b) INTO v_old FROM public.booking b WHERE b.id_business = l.o_id_business AND b.id = p_id_booking FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  IF v_old ->> 'status' <> 'pending' THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  INSERT INTO public.reservation (id_business, order_type, id_booking) VALUES (l.o_id_business, 'on_site', p_id_booking)
  ON CONFLICT (id_business, id_booking) WHERE id_booking IS NOT NULL DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT id INTO v_id FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking;
    RETURN pg_catalog.jsonb_build_object('id', v_id, 'already_open', true);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', v_id, 'insert', pg_catalog.jsonb_build_object('id_booking', p_id_booking), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.open_booking_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.open_booking_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.open_booking_bill(bigint) TO authenticated;

-- rpc/mark_booking_arrived.sql
CREATE FUNCTION public.mark_booking_arrived(p_id_booking bigint, p_id_place bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  SELECT id INTO v_bill FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking AND NOT is_discharged FOR UPDATE;
  UPDATE public.booking SET status = 'arrived', arrived_at = pg_catalog.now(), id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  IF v_bill IS NOT NULL AND p_id_place IS NOT NULL THEN
    PERFORM 1 FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place AND NOT is_deleted AND status = 'available';
    IF NOT FOUND THEN PERFORM public.fn_raise('PLACE_UNAVAILABLE', 'this place cannot be used', 'place', p_id_place); END IF;
    IF EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged) THEN
      PERFORM public.fn_raise('PLACE_TAKEN', 'this place still has another open bill', 'place', p_id_place);
    END IF;
    UPDATE public.reservation SET id_place = p_id_place, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business AND id = v_bill;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'arrived', 'id_place', p_id_place, 'id_reservation', v_bill), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.mark_booking_arrived(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_booking_arrived(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_booking_arrived(bigint, bigint) TO authenticated;

-- rpc/cancel_booking.sql
CREATE FUNCTION public.cancel_booking(p_id_booking bigint, p_status public.booking_status, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  IF p_status NOT IN ('cancelled', 'no_show') THEN PERFORM public.fn_raise('INVALID_VALUE', 'cancelled or no_show', 'booking', p_id_booking); END IF;
  PERFORM 1 FROM public.booking WHERE id_business = l.o_id_business AND id = p_id_booking FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'booking not found', 'booking', p_id_booking); END IF;
  IF EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_booking = p_id_booking AND NOT is_discharged FOR UPDATE) THEN
    PERFORM public.fn_raise('BOOKING_BILL_OPEN', 'give the deposit back or keep it as a fee, and close its bill first', 'booking', p_id_booking);
  END IF;
  UPDATE public.booking SET status = p_status, cancelled_at = pg_catalog.now(), note = COALESCE(p_note, note), id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_booking AND status = 'pending' RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('BOOKING_NOT_PENDING', 'this booking already arrived or was cancelled', 'booking', p_id_booking); END IF;
  PERFORM public.fn_log(l.o_id_business, 'booking', v_id, 'update', pg_catalog.jsonb_build_object('status', p_status, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_booking(bigint, public.booking_status, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_booking(bigint, public.booking_status, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_booking(bigint, public.booking_status, text) TO authenticated;

-- rpc/set_order_status.sql
CREATE FUNCTION public.set_order_status(p_id_customer_order_tracking bigint, p_status public.order_step)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');

  IF p_status IS NULL OR p_status IN ('preparing', 'cancelled') THEN
    PERFORM public.fn_raise('STATUS_NOT_ALLOWED', 'preparing is set by the approval, cancelled by cancel_online_order', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  PERFORM 1 FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, p_id_customer_order_tracking, p_status)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'order_status', v_id, 'insert', pg_catalog.jsonb_build_object('status', p_status, 'id_customer_order_tracking', p_id_customer_order_tracking), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_order_status(bigint, public.order_step) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_order_status(bigint, public.order_step) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_order_status(bigint, public.order_step) TO authenticated;

-- rpc/cancel_online_order.sql
CREATE FUNCTION public.cancel_online_order(p_id_customer_order_tracking bigint, p_reason text, p_is_wasted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_bill bigint; v_paid bigint; v_status public.order_step;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');

  IF pg_catalog.btrim(COALESCE(p_reason, '')) = '' THEN PERFORM public.fn_raise('NOTE_REQUIRED', 'say why, the customer sees it', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT id_reservation INTO v_bill FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order not found', 'customer_order_tracking', p_id_customer_order_tracking); END IF;
  SELECT paid INTO v_paid FROM public.reservation WHERE id_business = l.o_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id = p_id_customer_order_tracking FOR UPDATE;
  IF v_status NOT IN ('preparing', 'done') THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', 'the order is on its way or handed over', 'customer_order_tracking', p_id_customer_order_tracking);
  END IF;
  IF v_paid > 0 THEN PERFORM public.fn_raise('REFUND_FIRST', 'refund what the customer paid first', 'reservation', v_bill); END IF;
  UPDATE public.reservation_order SET is_deleted = true, is_wasted = COALESCE(p_is_wasted, false), deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id_reservation = v_bill AND parent_order_id IS NULL AND NOT is_deleted;
  INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason)
  VALUES (l.o_id_business, p_id_customer_order_tracking, 'cancelled', p_reason) RETURNING id INTO v_id;
  PERFORM public.discharge_reservation(l.o_id_business, v_bill);
  PERFORM public.fn_log(l.o_id_business, 'customer_order_tracking', v_id, 'update', pg_catalog.jsonb_build_object('status', 'cancelled', 'reason', p_reason, 'id_reservation', v_bill), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_online_order(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_online_order(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_online_order(bigint, text, boolean) TO authenticated;

-- rpc/set_line_done.sql
CREATE FUNCTION public.set_line_done(p_id_reservation_order bigint, p_is_done boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');

  UPDATE public.reservation_order SET is_done = COALESCE(p_is_done, true), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND (id = p_id_reservation_order OR parent_order_id = p_id_reservation_order) AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'order line not found', 'reservation_order', p_id_reservation_order); END IF;
  v_id := p_id_reservation_order;
  PERFORM public.fn_log(l.o_id_business, 'reservation_order', v_id, 'update', pg_catalog.jsonb_build_object('is_done', p_is_done), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_line_done(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_line_done(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_line_done(bigint, boolean) TO authenticated;

-- rpc/fn_money_back.sql
CREATE FUNCTION public.fn_money_back(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_amount bigint,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_rest bigint := COALESCE(p_amount, 0); v_base bigint; v_cust bigint; v_take bigint; v_open bigint; v_owes bigint;
  r1 bigint := 0; r2 bigint := 0; r3 bigint := 0;
BEGIN
  IF v_rest <= 0 THEN RETURN pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  SELECT id_business_customer INTO v_cust FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'debt'
   GROUP BY id_business_customer HAVING SUM(amount_in_base_currency) > 0 ORDER BY MIN(id) LIMIT 1;
  IF v_cust IS NOT NULL THEN
    SELECT debt INTO v_owes FROM public.business_customer WHERE id_business = p_id_business AND id = v_cust FOR UPDATE;
    v_open := public.fn_bill_open_debt(p_id_business, p_id_reservation, v_cust);
    v_take := LEAST(v_rest, v_open, v_owes);
    IF v_take > 0 THEN
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r1 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  v_take := LEAST(v_rest, COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                                     WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND type = 'write_off'), 0));
  IF v_take > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'write_off', -v_take, 0, p_id_staff, p_note);
    r2 := v_take; v_rest := v_rest - v_take;
  END IF;
  IF v_cust IS NOT NULL AND v_rest > 0 THEN
    v_take := LEAST(v_rest,
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt_write_off'), 0),
      COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction WHERE id_business = p_id_business
                  AND id_reservation = p_id_reservation AND id_business_customer = v_cust AND type = 'debt'), 0));
    IF v_take > 0 THEN
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt_write_off', -v_take, 0, v_cust, p_id_staff, p_note);
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (p_id_business, p_id_reservation, v_base, 1, 'debt', -v_take, 0, v_cust, p_id_staff, p_note);
      r3 := v_take; v_rest := v_rest - v_take;
    END IF;
  END IF;
  IF v_rest > 0 THEN
    IF p_refund_way IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose how the money goes back', 'reservation', p_id_reservation); END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (p_id_business, p_id_reservation, v_base, 1, 'refund', p_refund_way, -v_rest, 0, p_id_staff, p_note);
  END IF;
  RETURN pg_catalog.jsonb_build_object('debt', r1, 'write_off', r2, 'forgiven', r3, 'refund', v_rest);
END
$$;
ALTER FUNCTION public.fn_money_back(bigint, bigint, bigint, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_money_back(bigint, bigint, bigint, bigint, public.payment_method, text) FROM PUBLIC;

-- rpc/write_off_debt.sql
CREATE FUNCTION public.write_off_debt(p_request_key uuid, p_id_business_customer bigint, p_id_reservation bigint, p_amount bigint, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_base bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'write_off_debt',
    pg_catalog.jsonb_build_object('bc', p_id_business_customer, 'r', p_id_reservation, 'a', p_amount));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'business_customer', p_id_business_customer); END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
    id_business_customer, id_staff, note)
  VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt_write_off', p_amount, 0, p_id_business_customer, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', 'debt_write_off', 'amount', p_amount, 'id_business_customer', p_id_business_customer, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.write_off_debt(uuid, bigint, bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.write_off_debt(uuid, bigint, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.write_off_debt(uuid, bigint, bigint, bigint, text) TO authenticated;

-- rpc/refund_bill.sql
CREATE FUNCTION public.refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount bigint, p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_bill',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'a', p_amount, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT r.is_discharged OR p_amount IS NULL OR p_amount <= 0 OR p_amount > r.final_total THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'refund_bill is for a closed bill, at most its total; an open bill gets a discount', 'reservation', p_id_reservation);
  END IF;
  INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
  VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, 'amount', (r.total - r.final_total) + p_amount)
  ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = 'amount', value = EXCLUDED.value, id_staff = EXCLUDED.id_staff;
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_refund_way, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'refund_bill', p_amount, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_bill(uuid, bigint, bigint, public.payment_method, text) TO authenticated;

-- rpc/return_items.sql
CREATE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) TO authenticated;

-- rpc/correct_transaction.sql
CREATE FUNCTION public.correct_transaction(p_request_key uuid, p_id_transaction bigint, p_payment_method public.payment_method,
  p_id_business_customer bigint, p_id_currency bigint, p_amount bigint, p_settle_way text, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; o public.reservation_transaction%ROWTYPE; r public.reservation%ROWTYPE; ch record;
  v_method public.payment_method; v_cust bigint; v_cur bigint; v_amt bigint; v_new bigint; v_gap bigint; v_base bigint;
  v_settled jsonb := '{}'::jsonb; v_moves boolean; p_id_reservation bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'correct_transaction', pg_catalog.jsonb_build_object(
    't', p_id_transaction, 'm', p_payment_method, 'bc', p_id_business_customer, 'c', p_id_currency, 'a', p_amount, 'w', p_settle_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'reservation_transaction', p_id_transaction); END IF;
  p_id_reservation := o.id_reservation;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
  IF o.is_change OR o.type IN ('write_off', 'debt_write_off') OR o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'change rows, write-offs and cancellations have nothing to correct', 'reservation_transaction', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
  END IF;
  v_moves := o.type IN ('payment', 'refund', 'debt_payment', 'tip');
  v_method := CASE WHEN v_moves THEN COALESCE(p_payment_method, o.payment_method) END;
  v_cust := CASE WHEN o.type IN ('debt', 'debt_payment') THEN COALESCE(p_id_business_customer, o.id_business_customer) ELSE o.id_business_customer END;
  v_cur := CASE WHEN v_moves THEN COALESCE(p_id_currency, o.id_currency) ELSE o.id_currency END;
  v_amt := CASE WHEN v_moves AND p_amount IS NOT NULL THEN CASE WHEN o.type = 'refund' THEN -pg_catalog.abs(p_amount) ELSE pg_catalog.abs(p_amount) END ELSE o.amount END;
  IF (p_payment_method IS NOT NULL AND NOT v_moves) OR ((p_id_currency IS NOT NULL OR p_amount IS NOT NULL) AND NOT v_moves)
     OR (p_amount IS NOT NULL AND p_amount = 0)
     OR (v_method IS NOT DISTINCT FROM o.payment_method AND v_cust IS NOT DISTINCT FROM o.id_business_customer
         AND v_cur = o.id_currency AND v_amt = o.amount) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'nothing to correct, or this change is not allowed for this kind of row', 'reservation_transaction', o.id);
  END IF;
  IF v_cust IS DISTINCT FROM o.id_business_customer THEN
    PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = v_cust AND is_active AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', v_cust); END IF;
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = v_cur AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', v_cur); END IF;

  -- cancel the row and its change rows, then save the corrected copy and the change again with it
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
    id_reversed_transaction, note)
  VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note);
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount,
    amount_in_base_currency, id_business_customer, id_staff, id_corrected_transaction, note)
  VALUES (l.o_id_business, o.id_reservation, v_cur, 1, o.type, v_method, v_amt, 0, v_cust, o.id_staff, o.id, p_note)
  RETURNING id INTO v_new;
  FOR ch IN SELECT c.* FROM public.reservation_transaction c WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id
               AND c.is_change AND c.id_reversed_transaction IS NULL
               AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id) LOOP
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
      id_reversed_transaction, note)
    VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note);
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, is_change,
      id_payment_transaction, amount, amount_in_base_currency, id_staff, id_corrected_transaction, note)
    VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, 'refund', 'cash', true, v_new, ch.amount, 0, ch.id_staff, ch.id, p_note);
  END LOOP;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation;
  IF r.is_discharged THEN
    v_gap := r.final_total - r.paid;
    SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
    IF v_gap > 0 AND p_settle_way = 'write_off' THEN
      IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
        PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency, id_staff, note)
      VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'write_off', v_gap, 0, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('write_off', v_gap);
    ELSIF v_gap > 0 AND p_settle_way = 'debt' THEN
      PERFORM 1 FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer AND is_active AND NOT is_deleted FOR UPDATE;
      IF NOT FOUND THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'choose an active customer', 'business_customer', p_id_business_customer); END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
        id_business_customer, id_staff, note)
      VALUES (l.o_id_business, o.id_reservation, v_base, 1, 'debt', v_gap, 0, p_id_business_customer, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('debt', v_gap);
    ELSIF v_gap < 0 THEN
      IF p_settle_way NOT IN ('cash', 'card', 'transfer') THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'choose how the extra goes back: cash, card or transfer', 'reservation', o.id_reservation);
      END IF;
      v_settled := public.fn_money_back(l.o_id_business, l.o_id_staff, o.id_reservation, -v_gap, p_settle_way::public.payment_method, p_note);
    ELSIF v_gap > 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'the bill is now short: settle it as write_off or debt', 'reservation', o.id_reservation);
    END IF;
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'update', pg_catalog.jsonb_build_object(
    'corrected_by', v_new, 'payment_method', v_method, 'id_business_customer', v_cust, 'id_currency', v_cur, 'amount', v_amt,
    'settled', v_settled, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('cancelled', o.id, 'corrected', v_new, 'settled', v_settled));
END
$$;
ALTER FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_transaction(uuid, bigint, public.payment_method, bigint, bigint, bigint, text, text) TO authenticated;

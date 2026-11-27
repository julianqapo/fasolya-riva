-- move_bill(p_id_reservation bigint, p_id_place bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Move a table's open bill to another free table (owner, 2026-11-27: "Move" on the Floor, as designed in
--            parked/apple-design/). Everything stays on the bill (its dishes, payments, discount, the customers who joined
--            it); only its table changes. Dishes not printed yet print with the new table's number.
--            Why: guests change tables (too cold on the terrace, a bigger group); without it the waiter would close the
--            bill and type every dish again on the new table.
-- INPUTS:    p_id_reservation  the bill the waiter picked
--            p_id_place        the table it moves to
-- OUTPUT:    {"id": the bill, "id_place": its table now, "moved": false when it already sat there (a "Try again")}
-- TABLES:    place (read), reservation (UPDATE id_place), log (insert, fn_log)
-- LOCKS:     business lock and staff row (fn_staff_login); the new table FOR SHARE (a removal or a close for repair at the
--            same second waits); then the bill FOR UPDATE (LOCK BEFORE READ, lock order: place, then bill); the
--            one-open-bill-per-place UNIQUE rule answers a table taken at the same second
-- CHECKS:    permission 'take_orders'; a bill of this business (NOT_FOUND), still open (BILL_CLOSED), sitting at a table
--            (ORDER_TYPE_NOT_ALLOWED: a takeaway or delivery has none); a table of this business (NOT_FOUND), available
--            and not removed (PLACE_UNAVAILABLE, also held by trg_reservation_place_available); free (PLACE_TAKEN)
-- CALLED BY: staff app: Floor ("Move")
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE). A repeat with the same table changes nothing, so it needs no request key.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND, BILL_CLOSED, ORDER_TYPE_NOT_ALLOWED, PLACE_UNAVAILABLE,
--            PLACE_TAKEN

CREATE FUNCTION public.move_bill(p_id_reservation bigint, p_id_place bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_place public.place%ROWTYPE; v_bill public.reservation%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  SELECT * INTO v_place FROM public.place WHERE id_business = l.o_id_business AND id = p_id_place FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place); END IF;
  SELECT * INTO v_bill FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation); END IF;
  IF v_bill.is_discharged THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', p_id_reservation); END IF;
  IF v_bill.id_place IS NULL THEN
    PERFORM public.fn_raise('ORDER_TYPE_NOT_ALLOWED', 'only a bill at a table moves to another table', 'reservation', p_id_reservation);
  END IF;
  IF v_bill.id_place = p_id_place THEN   -- already there: a "Try again" after a lost reply
    RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'id_place', p_id_place, 'moved', false);
  END IF;
  IF v_place.is_deleted OR v_place.status = 'not_available' THEN
    PERFORM public.fn_raise('PLACE_UNAVAILABLE', pg_catalog.format('place %s cannot be used', p_id_place), 'place', p_id_place);
  END IF;
  BEGIN
    UPDATE public.reservation SET id_place = p_id_place, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = p_id_reservation;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('PLACE_TAKEN', pg_catalog.format('place %s already has an open bill', p_id_place), 'place', p_id_place);
  END;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('id_place', p_id_place, 'from_place', v_bill.id_place), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'id_place', p_id_place, 'moved', true);
END
$$;
ALTER FUNCTION public.move_bill(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.move_bill(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.move_bill(bigint, bigint) TO authenticated;

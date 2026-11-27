-- set_bill_request(p_id_reservation bigint, p_requested boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The waiter marks that a table asked for the bill ("Wants bill" on the Floor), or takes the mark off (owner,
--            2026-11-27). Asking again keeps the first time, so the Floor shows how long the table has been waiting.
--            The mark ends by itself when the bill is paid in full or closed (trg_reservation_clear_bill_request).
-- INPUTS:    p_id_reservation  the bill the waiter picked
--            p_requested       true = the table asked for the bill, false = take the mark off
-- OUTPUT:    {"id": the bill, "bill_requested_at": the time, or null}
-- TABLES:    reservation (UPDATE bill_requested_at), log (insert, fn_log)
-- LOCKS:     business lock and staff row (fn_staff_login); the bill FOR UPDATE (LOCK BEFORE READ: a close or a payment at
--            the same second waits, and the clear trigger then sees the new state)
-- CHECKS:    permission 'take_orders'; a bill of this business (NOT_FOUND); still open (BILL_CLOSED); a choice (INVALID_VALUE)
-- CALLED BY: staff app: Floor and Bill ("Wants bill")
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE). Asking twice changes nothing, so it needs no request key.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND, BILL_CLOSED, INVALID_VALUE

CREATE FUNCTION public.set_bill_request(p_id_reservation bigint, p_requested boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_at timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  IF p_requested IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'say whether the table asked for the bill', 'reservation', p_id_reservation); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation); END IF;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', p_id_reservation); END IF;
  UPDATE public.reservation
     SET bill_requested_at = CASE WHEN p_requested THEN COALESCE(bill_requested_at, pg_catalog.now()) END, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = p_id_reservation
  RETURNING bill_requested_at INTO v_at;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('bill_requested', p_requested), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_reservation, 'bill_requested_at', v_at);
END
$$;
ALTER FUNCTION public.set_bill_request(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_bill_request(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_bill_request(bigint, boolean) TO authenticated;

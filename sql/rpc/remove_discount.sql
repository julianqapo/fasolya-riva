-- remove_discount(p_id_reservation bigint, p_id_invoice bigint, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Removes the discount of a bill (only while it is open) or of a supplier invoice (any time).
--            The totals follow by trigger. These are hard deletes on the SOFT-DELETE RULE's list.
-- INPUTS:    exactly one of the bill and the invoice; p_request_key (REQUEST KEY RULE, 0251): "Try again" after a lost reply
--            returns the first result instead of NOT_FOUND ("no discount"). Example: the manager removes table 4's discount,
--            the reply is lost, and Try again said "It was changed on another device". Last and with a default (Going back).
-- OUTPUT:    {"removed": true}
-- TABLES:    request_key, reservation or invoice (lock), the discount table (delete), log
-- LOCKS:     business lock and staff row, request_key; the bill or the invoice FOR UPDATE
-- CHECKS:    permission 'corrections' for a bill (0262), 'receive_stock' for an invoice; one target (INVALID_VALUE); it is in this business (NOT_FOUND); the bill is open (BILL_CLOSED); a
--            discount exists (NOT_FOUND)
-- CALLED BY: bill and invoice screens
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0251).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, NOT_FOUND, BILL_CLOSED, REQUEST_KEY_REUSED, SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259)

CREATE FUNCTION public.remove_discount(p_id_reservation bigint, p_id_invoice bigint, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_id bigint; v_prev jsonb; v_out jsonb := pg_catalog.jsonb_build_object('removed', true);
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice', NULL, NULL);
  END IF;
  -- ONE WRITE-OFF PERMISSION RULE (0262): a bill's discount is in 'corrections' too; a 100% discount closed an eaten bill free
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'corrections' ELSE 'receive_stock' END);
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'remove_discount',
      pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_id_invoice));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
  IF p_id_reservation IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
    END IF;
    DELETE FROM public.reservation_discount WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this bill has no discount', 'reservation', p_id_reservation); END IF;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    DELETE FROM public.invoice_discount WHERE id_business = l.o_id_business AND id_invoice = p_id_invoice RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this invoice has no discount', 'invoice', p_id_invoice); END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.remove_discount(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_discount(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_discount(bigint, bigint, uuid) TO authenticated;

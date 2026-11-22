-- cancel_invoice_transaction(p_id_invoice_transaction bigint, p_note text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Cancels one supplier money row with a reversal row (REVERSAL RULE).
-- INPUTS:    the row; a note
-- OUTPUT:    {"cancelled": id of the reversal}
-- TABLES:    invoice (lock), invoice_transaction (read, insert), log
-- LOCKS:     business lock and staff row; the invoice FOR UPDATE
-- CHECKS:    permission 'cancel_supplier_payment'; row in this business (NOT_FOUND), not a cancellation
--            (ALREADY_A_REVERSAL), not already cancelled (ALREADY_CANCELLED); paid never below 0, no overpay,
--            cash in the drawer (by trigger)
-- CALLED BY: invoices page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Not keyed: a second cancel finds the row cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, OVERPAY, REFUND_TOO_BIG, INSUFFICIENT_FUNDS

CREATE FUNCTION public.cancel_invoice_transaction(p_id_invoice_transaction bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.invoice_transaction%ROWTYPE; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_supplier_payment');
  SELECT * INTO o FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id = p_id_invoice_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', p_id_invoice_transaction), 'invoice_transaction', p_id_invoice_transaction);
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = o.id_invoice FOR UPDATE;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'invoice_transaction', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'invoice_transaction', o.id);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, id_reversed_transaction, note)
  VALUES (l.o_id_business, o.id_supplier, o.id_invoice, o.id_currency, 1, o.type, o.payment_method, -o.amount, 0, 0, o.id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', o.id, 'insert',
    pg_catalog.jsonb_build_object('cancelled_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_invoice_transaction(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_invoice_transaction(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_invoice_transaction(bigint, text) TO authenticated;

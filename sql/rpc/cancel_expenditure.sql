-- cancel_expenditure(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cancels an expense with a reversal row (REVERSAL RULE: currency, rate and staff come from the original).
-- INPUTS:    the row; a note; p_request_key (REQUEST KEY RULE, 0248): "Try again" after a lost reply returns the first result
--            instead of ALREADY_CANCELLED. Last and with a default, so an app on the version before (no key) still cancels
--            as before (Going back).
-- OUTPUT:    {"id": the row}
-- TABLES:    request_key, expenditure (read, insert), log
-- LOCKS:     business lock and staff row, request_key; a second cancel waits on the business lock, then sees ALREADY_CANCELLED
--            (UNIQUE (id_business, id_reversed_transaction) holds it on the table)
-- CHECKS:    permission 'cancel_expense'; row in this business (NOT_FOUND), not a cancellation (ALREADY_A_REVERSAL), not already cancelled
--            (ALREADY_CANCELLED); cash in the drawer (INSUFFICIENT_FUNDS) and tips (TIPS_EXCEEDED), by trigger
-- CALLED BY: expenses / drawer page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0248); without a key a second cancel finds the row cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, REQUEST_KEY_REUSED

CREATE FUNCTION public.cancel_expenditure(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_expense');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_expenditure', pg_catalog.jsonb_build_object('t', p_id));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.expenditure o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'expenditure', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'expenditure', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'expenditure', p_id);
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, recipient_name, id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_expenditure_type')::bigint, (v_old ->> 'id_currency')::bigint, 1, -(v_old ->> 'amount')::numeric, 0,
    (v_old ->> 'payment_method')::public.payment_method, (v_old ->> 'id_staff')::bigint, 'x', p_id, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_expenditure(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_expenditure(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_expenditure(bigint, text, uuid) TO authenticated;

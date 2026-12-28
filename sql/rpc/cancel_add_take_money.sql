-- cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cancels a cash in / out or tip payout with a reversal row (REVERSAL RULE: currency, rate, staff, tip flag
--            and payment method come from the original, 0444).
-- INPUTS:    the row; a note; p_request_key (REQUEST KEY RULE, 0248): "Try again" after a lost reply returns the first result
--            instead of ALREADY_CANCELLED. Last and with a default, so an app on the version before (no key) still cancels
--            as before (Going back).
-- OUTPUT:    {"id": the row}
-- TABLES:    request_key, add_take_money (read, insert), log
-- LOCKS:     business lock and staff row, request_key; a second cancel waits on the business lock, then sees ALREADY_CANCELLED
--            (UNIQUE (id_business, id_reversed_transaction) holds it on the table)
-- CHECKS:    permission 'cancel_cash_drawer'; row in this business (NOT_FOUND), not a cancellation (ALREADY_A_REVERSAL), not already cancelled
--            (ALREADY_CANCELLED); cash in the drawer (INSUFFICIENT_FUNDS) and tips (TIPS_EXCEEDED), by trigger
-- CALLED BY: expenses / drawer page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0248); without a key a second cancel finds the row cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, REQUEST_KEY_REUSED

CREATE FUNCTION public.cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_cash_drawer');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_add_take_money', pg_catalog.jsonb_build_object('t', p_id));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.add_take_money o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'add_take_money', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'add_take_money', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'add_take_money', p_id);
  END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency,
    id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_currency')::bigint, 1, (v_old ->> 'id_staff')::bigint, -(v_old ->> 'amount')::numeric, 0, p_id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_add_take_money(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_add_take_money(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_add_take_money(bigint, text, uuid) TO authenticated;

-- cancel_transaction(p_id_transaction bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cancels one money row of a bill with a reversal row (REVERSAL RULE: currency, method and staff
--            come from the original). A payment's change rows are cancelled with it; a change row is never
--            cancelled on its own. On a closed bill a cancelled payment fails at the end (BILL_CLOSED):
--            a closed bill changes only through the corrections.
-- INPUTS:    the money row; a note; p_request_key (REQUEST KEY RULE, 0231): "Try again" after a lost reply returns the first
--            result instead of ALREADY_CANCELLED. Example: on slow Wi-Fi the cashier cancels a mistyped payment, the reply
--            is lost, and Try again said "Already cancelled", so they could not tell whether it worked. Last and with a
--            default, so an app on the version before (no key) still cancels as before (Going back).
-- OUTPUT:    {"cancelled": [ids of the reversal rows]}
-- TABLES:    request_key, reservation (lock), reservation_transaction (read, insert), log
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE
-- CHECKS:    permission 'cancel_payment', and 'corrections' too for a write-off ('write_off', 'debt_write_off': WRITE-OFF
--            PERMISSION RULE, 0268: undoing a write-off brings a debt back, and cancelling one changes what was forgiven, so it
--            needs the permission that makes one; NO_PERMISSION); the row is in this business (NOT_FOUND), not itself a cancellation
--            (ALREADY_A_REVERSAL), not already cancelled (ALREADY_CANCELLED), not a change row (CHANGE_LINKED); a customer's
--            debt that would go below 0 because part of it was already paid (DEBT_ALREADY_PAID), or that would change on a
--            removed customer (CUSTOMER_REMOVED): the table rules refuse both, and the function names the reason (0130); a
--            debt that would leave less owed on its bill than was paid on it (DEBT_ALREADY_PAID, by trigger, PAID DEBT STAYS, 0140)
-- CALLED BY: bill screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Keyed (0231); without a key a second cancel finds the row cancelled.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, ALREADY_A_REVERSAL, ALREADY_CANCELLED, CHANGE_LINKED, BILL_CLOSED,
--            REFUND_TOO_BIG, REFUND_MORE_THAN_PAID (cancelling a debt payment already refunded, by trigger, 0414),
--            INSUFFICIENT_FUNDS, TIPS_EXCEEDED (a tip already handed to staff, by trigger), DEBT_ALREADY_PAID,
--            CUSTOMER_REMOVED, CURRENCY_INACTIVE (money back into a currency turned off, 0269), REQUEST_KEY_REUSED

CREATE FUNCTION public.cancel_transaction(p_id_transaction bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.reservation_transaction%ROWTYPE; v_ids jsonb := '[]'::jsonb; v_id bigint; ch record;
  v_con text; v_prev jsonb;
BEGIN
BEGIN
    SELECT * INTO l FROM public.fn_staff_login('cancel_payment');
    IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE)
      v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_transaction',
        pg_catalog.jsonb_build_object('t', p_id_transaction));
      IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
    END IF;
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id = p_id_transaction;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('payment %s not found', p_id_transaction), 'reservation_transaction', p_id_transaction);
    END IF;
    -- WRITE-OFF PERMISSION RULE (0268, 0424): only who may forgive may take a forgiving back; an online overpayment
    -- received (+) cannot be cancelled (return it via refund_overpayment), and undoing an overpayment return needs corrections.
    IF o.type = 'overpayment' AND o.amount > 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'an overpayment cannot be cancelled; return it with refund_overpayment', 'reservation_transaction', o.id);
    END IF;
    IF (o.type IN ('write_off', 'debt_write_off') OR o.type = 'overpayment') AND NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission corrections needed to cancel this row', 'reservation_transaction', o.id);
    END IF;
    PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = o.id_reservation FOR UPDATE;
    IF o.id_reversed_transaction IS NOT NULL THEN
      PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'reservation_transaction', o.id);
    END IF;
    IF o.is_change THEN
      PERFORM public.fn_raise('CHANGE_LINKED', 'change is cancelled only with its payment', 'reservation_transaction', o.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
      PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'reservation_transaction', o.id);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_reversed_transaction, note)
    VALUES (l.o_id_business, o.id_reservation, o.id_currency, 1, o.type, -o.amount, 0, o.id, p_note)
    RETURNING id INTO v_id;
    v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    FOR ch IN SELECT c.* FROM public.reservation_transaction c
               WHERE c.id_business = l.o_id_business AND c.id_payment_transaction = o.id AND c.is_change
                 AND c.id_reversed_transaction IS NULL
                 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                                  WHERE x.id_business = c.id_business AND x.id_reversed_transaction = c.id)
    LOOP
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_reversed_transaction, note)
      VALUES (l.o_id_business, ch.id_reservation, ch.id_currency, 1, ch.type, -ch.amount, 0, ch.id, p_note)
      RETURNING id INTO v_id;
      v_ids := v_ids || pg_catalog.to_jsonb(v_id);
    END LOOP;
    PERFORM public.fn_log(l.o_id_business, 'reservation_transaction', o.id, 'insert',
      pg_catalog.jsonb_build_object('cancelled', v_ids, 'note', p_note), l.o_id_staff, NULL);
    IF p_request_key IS NOT NULL THEN
      RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('cancelled', v_ids));
    END IF;
    RETURN pg_catalog.jsonb_build_object('cancelled', v_ids);
EXCEPTION WHEN check_violation THEN
  -- DEBT RULE: the customer's debt table rules refuse it; give the cashier the reason and the next step (CLEAR ERRORS, 0130)
  GET STACKED DIAGNOSTICS v_con = CONSTRAINT_NAME;
  IF v_con = 'business_customer_debt_check' THEN
    PERFORM public.fn_raise('DEBT_ALREADY_PAID', 'part of this debt was already paid: cancel that payment first', 'reservation_transaction', p_id_transaction);
  ELSIF v_con = 'business_customer_removed_no_debt_check' THEN
    PERFORM public.fn_raise('CUSTOMER_REMOVED', 'this customer was removed: their debt can no longer change', 'reservation_transaction', p_id_transaction);
  END IF;
  RAISE;
END;
END
$$;
ALTER FUNCTION public.cancel_transaction(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_transaction(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_transaction(bigint, text, uuid) TO authenticated;

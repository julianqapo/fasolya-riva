-- record_payment(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_id_currency bigint,
--   p_payment_method public.payment_method, p_change_amount numeric DEFAULT 0, p_change_id_currency bigint DEFAULT NULL,
--   p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false, p_note text DEFAULT NULL, p_pay_for numeric DEFAULT NULL)
--   RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   A payment on a bill before it closes (paying in parts), with change and tip (fn_take_payment).
--            An open bill may be paid above its total; close_bill gives the extra back (OPEN BILL RULE).
-- INPUTS:    p_request_key; the bill; the money handed over (amount as typed, a plain number with at most 3 decimals, MONEY IS A NUMBER RULE; currency,
--            method); change given back; a tip, or keep the change; a note; what this money pays for (0232, with all
--            the change back too since 0281: the rest of the bill goes on a debt, a write-off or another payer)
-- OUTPUT:    see fn_take_payment
-- TABLES:    see fn_take_payment; request_key, log
-- LOCKS:     business lock and staff row, request_key, then as fn_take_payment
-- CHECKS:    permission 'take_payment'; everything fn_take_payment checks
-- CALLED BY: payment screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, and those of fn_take_payment

CREATE FUNCTION public.record_payment(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_id_currency bigint,
  p_payment_method public.payment_method, p_change_amount numeric DEFAULT 0, p_change_id_currency bigint DEFAULT NULL,
  p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false, p_note text DEFAULT NULL, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_res jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_payment', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'pf', p_pay_for));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  v_res := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency, p_payment_method,
    p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note, p_pay_for);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('payment', v_res, 'amount', p_amount, 'id_currency', p_id_currency), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_res);
END
$$;
ALTER FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_payment(uuid, bigint, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, text, numeric) TO authenticated;

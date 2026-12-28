-- record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
--   p_note text DEFAULT NULL, p_payment_method public.payment_method DEFAULT 'cash') RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cash put into the drawer (positive) or taken out (negative; the app sets the sign from the Put / Take
--            button), always cash. Handing tips to staff is a take-out with p_is_tip_payout (TIP RULE) and may be
--            cash, card or transfer (0444): cash lowers both drawer balance and tips; card/transfer lowers tips only.
-- INPUTS:    p_request_key; the amount with its sign; the currency; whether it is tip money handed out; a note;
--            the payment method (default 'cash'; card/transfer allowed only when p_is_tip_payout is true)
-- OUTPUT:    {"id": the row}
-- TABLES:    currency (read), add_take_money (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'cash_drawer'; amount <> 0 (INVALID_VALUE); a tip payout takes money out (INVALID_VALUE);
--            non-tip moves are cash only and method is not NULL (INVALID_VALUE, and add_take_money_method_check);
--            an active currency (NOT_FOUND); drawer (cash only) and tips never below 0 (INSUFFICIENT_FUNDS, TIPS_EXCEEDED, by trigger)
-- CALLED BY: drawer page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, RATE_MISSING, REQUEST_KEY_*, AMOUNT_DECIMALS, NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL, p_payment_method public.payment_method DEFAULT 'cash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  -- method joins the fingerprint only when not 'cash', so an in-flight retry from before 0444 keeps its fingerprint
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money',
    pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout)
    || CASE WHEN p_payment_method IS DISTINCT FROM 'cash' THEN pg_catalog.jsonb_build_object('m', p_payment_method) ELSE '{}'::jsonb END);
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'add_take_money', NULL);

  IF p_amount IS NULL OR p_amount = 0 OR (COALESCE(p_is_tip_payout, false) AND p_amount > 0)
     OR p_payment_method IS NULL OR (NOT COALESCE(p_is_tip_payout, false) AND p_payment_method <> 'cash') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an amount that is not 0; handing out tips takes money out; cash in or out is always cash', 'add_take_money', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, payment_method, note)
  VALUES (l.o_id_business, p_id_currency, 1, l.o_id_staff, p_amount, 0, COALESCE(p_is_tip_payout, false), p_payment_method, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object(
    'amount', p_amount, 'id_currency', p_id_currency, 'is_tip_payout', p_is_tip_payout, 'method', p_payment_method), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text, public.payment_method) TO authenticated;

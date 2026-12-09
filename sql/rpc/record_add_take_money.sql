-- record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
--   p_note text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Cash put into the drawer (positive) or taken out (negative; the app sets the sign from the Put / Take
--            button). Handing tips to staff is a take-out with p_is_tip_payout (TIP RULE). Always cash.
-- INPUTS:    p_request_key; the amount with its sign; the currency; whether it is tip money handed out; a note
-- OUTPUT:    {"id": the row}
-- TABLES:    currency (read), add_take_money (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'cash_drawer'; amount <> 0 (INVALID_VALUE); a tip payout takes money out (INVALID_VALUE); an active currency (NOT_FOUND);
--            drawer and tips never below 0 (INSUFFICIENT_FUNDS, TIPS_EXCEEDED, by trigger)
-- CALLED BY: drawer page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, RATE_MISSING, REQUEST_KEY_*, AMOUNT_DECIMALS, NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money', pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'add_take_money', NULL);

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
ALTER FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) TO authenticated;

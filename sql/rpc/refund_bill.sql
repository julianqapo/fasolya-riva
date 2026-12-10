-- refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_refund_way public.payment_method, p_note text,
--   p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Money back on a closed bill with no item coming back (a complaint): raises the bill's discount by the
--            amount (a percent discount is first turned into the amount it took off), then gives the same amount back
--            as MONEY BACK says. The bill ends balanced (CLOSED BILL BALANCE RULE).
-- INPUTS:    p_request_key; the closed bill; how much (base currency); how money goes back; a note saying why
-- INPUTS (0253): p_debts, whose tab the money comes off and how much: [{"id_business_customer", "amount"}] (base currency);
--            NULL = everyone on the bill's tab, the first put on it first; [] = nobody's (SEVERAL ON THE TAB RULE, fn_money_back)
-- INPUTS (0276): p_refund_id_currency, the currency the money goes back in, any active one (REFUND CURRENCY RULE); NULL =
--            the base currency, sent only by an app one version back (Going back)
-- OUTPUT:    {"id_reservation", "money_back"} (money_back.refund_money: what is handed over, in its currency)
-- TABLES:    reservation (lock), reservation_discount (upsert), reservation_transaction (insert), log
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE; then as fn_money_back
-- CHECKS:    permission 'corrections'; a note (NOTE_REQUIRED); a closed bill of this business (NOT_FOUND, INVALID_VALUE: an
--            open bill gets a discount instead); 0 < amount <= final_total (INVALID_VALUE)
-- CALLED BY: bill history screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOTE_REQUIRED, NOT_FOUND, INVALID_VALUE, INSUFFICIENT_FUNDS, AMOUNT_DECIMALS,
--            CUSTOMER_REMOVED (fn_money_back: what was forgiven of a removed customer's debt, 0252), BILL_CHANGED, REFUND_MORE_THAN_PAID
--            (fn_money_back, 0253), NUMBER_TOO_BIG (fn_check_amount)

CREATE FUNCTION public.refund_bill(p_request_key uuid, p_id_reservation bigint, p_amount numeric, p_refund_way public.payment_method, p_note text,
  p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; r public.reservation%ROWTYPE; v_back jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'refund_bill',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'a', p_amount, 'w', p_refund_way, 'ds', p_debts, 'rc', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'reservation', NULL);
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT r.is_discharged OR p_amount IS NULL OR p_amount <= 0 OR p_amount > r.final_total THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'refund_bill is for a closed bill, at most its total; an open bill gets a discount', 'reservation', p_id_reservation);
  END IF;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (trg_reservation_discount_guard)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
  VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, 'amount', (r.total - r.final_total) + p_amount)
  ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = 'amount', value = EXCLUDED.value, id_staff = EXCLUDED.id_staff;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_refund_way, p_note, p_debts, p_refund_id_currency);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'refund_bill', p_amount, 'money_back', v_back, 'note', p_note), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.refund_bill(uuid, bigint, numeric, public.payment_method, text, jsonb, bigint) TO authenticated;

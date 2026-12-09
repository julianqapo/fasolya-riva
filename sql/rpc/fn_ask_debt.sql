-- fn_ask_debt(p_id_business bigint, p_id_staff bigint, p_id_join_table bigint, p_amount numeric) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): staff ask a guest at the table, picked by their seat, to confirm a debt of
--            p_amount (the business's base currency). The customer's app asks them at once (trg_debt_request_push); the
--            bill cannot close on this debt until they confirm.
-- INPUTS:    the business and the staff member (from the caller's login), the seat, the amount
-- OUTPUT:    {"id": the request}
-- TABLES:    join_table, reservation (read, lock), debt_request (insert)
-- LOCKS:     the bill FOR UPDATE (a bill's requests are held by their bill: LOCK BEFORE READ RULE)
-- CHECKS:    an amount above 0 within the number limit (INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG); the seat is this
--            business's (NOT_FOUND); the bill is open (BILL_CLOSED); the guest is still at it (CUSTOMER_LEFT); no request of
--            this seat waits or is confirmed already (DEBT_ALREADY_ASKED: remove it to ask another amount)
-- CALLED BY: rpc/ask_debt.sql (staff, cloud mode), rpc/ask_debt_server.sql (a hybrid shop PC)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG, NOT_FOUND, BILL_CLOSED, CUSTOMER_LEFT, DEBT_ALREADY_ASKED, AMOUNT_DECIMALS (fn_check_amount)

CREATE FUNCTION public.fn_ask_debt(p_id_business bigint, p_id_staff bigint, p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j public.join_table%ROWTYPE; v_closed boolean; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'how much is the debt', 'join_table', p_id_join_table); END IF;
  IF p_amount < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a debt is more than 0', 'join_table', p_id_join_table); END IF;
  PERFORM public.fn_check_amount(p_amount, 'join_table', p_id_join_table);
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such guest at this business', 'join_table', p_id_join_table); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = j.id_reservation FOR UPDATE;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', j.id_reservation); END IF;
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;   -- read again under the bill
  IF j.is_discharged THEN PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', p_id_join_table); END IF;
  IF EXISTS (SELECT 1 FROM public.debt_request WHERE id_business = p_id_business AND id_join_table = p_id_join_table
               AND status IN ('pending', 'confirmed')) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ASKED', 'this guest already has a debt asked: remove it to ask another amount', 'join_table', p_id_join_table);
  END IF;
  INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount)
  VALUES (p_id_business, p_id_join_table, p_id_staff, p_amount) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_ask_debt(bigint, bigint, bigint, numeric) FROM PUBLIC;

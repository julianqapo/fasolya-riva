-- fn_remove_debt_request(p_id_business bigint, p_id_debt_request bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): staff take a debt request back while the bill is open: one asked of the wrong
--            guest or for the wrong amount, waiting or already confirmed, or a denial they have read. The customer's app
--            stops asking, and a phone they shared is erased. Taking it back again answers the same (a retry is not an error).
-- INPUTS:    the business (from the caller's login), the request
-- OUTPUT:    {"id", "status": "removed"}
-- TABLES:    debt_request (read, update), join_table, reservation (read, lock)
-- LOCKS:     the bill FOR UPDATE, then the request FOR UPDATE (bill → request, as close_bill)
-- CHECKS:    the request is this business's (NOT_FOUND); its bill is open (BILL_CLOSED); it is not the bill's debt already
--            (DEBT_ALREADY_USED) nor ended (DEBT_REQUEST_ENDED: the customer deleted their account)
-- CALLED BY: rpc/remove_debt_request.sql (staff, cloud mode), rpc/remove_debt_request_server.sql (a hybrid shop PC)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NOT_FOUND, BILL_CLOSED, DEBT_ALREADY_USED, DEBT_REQUEST_ENDED

CREATE FUNCTION public.fn_remove_debt_request(p_id_business bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_closed boolean; v_status text;
BEGIN
  SELECT j.id_reservation INTO v_bill FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such debt request', 'debt_request', p_id_debt_request); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.debt_request WHERE id_business = p_id_business AND id = p_id_debt_request FOR UPDATE;
  IF v_status = 'removed' THEN RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', 'removed'); END IF;
  IF v_status = 'used' THEN PERFORM public.fn_raise('DEBT_ALREADY_USED', 'this debt is already on the closed bill', 'debt_request', p_id_debt_request); END IF;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', v_bill); END IF;
  IF v_status = 'closed' THEN PERFORM public.fn_raise('DEBT_REQUEST_ENDED', 'this request ended: the customer deleted their account', 'debt_request', p_id_debt_request); END IF;
  UPDATE public.debt_request SET status = 'removed', ended_at = pg_catalog.now(), name = NULL, phone_number = NULL
   WHERE id_business = p_id_business AND id = p_id_debt_request;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', 'removed');
END
$$;
ALTER FUNCTION public.fn_remove_debt_request(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_remove_debt_request(bigint, bigint) FROM PUBLIC;

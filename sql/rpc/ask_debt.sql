-- ask_debt(p_id_join_table bigint, p_amount numeric) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): staff ask a guest who joined the table to confirm a debt (fn_ask_debt). The
--            customer's app asks them; the bill closes on this debt only once they confirm.
-- INPUTS:    the guest's seat (picked by nickname in the Close bill window), the amount in the base currency
-- OUTPUT:    {"id": the request}
-- TABLES:    through fn_ask_debt; log (insert)
-- LOCKS:     business lock and staff row; the bill FOR UPDATE (fn_ask_debt)
-- CHECKS:    permission 'take_payment'; not a hybrid business, whose shop PC asks (HYBRID_READ_ONLY); those of fn_ask_debt
-- CALLED BY: the staff app's Bill page (Close bill window), on the cloud
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, HYBRID_READ_ONLY, and those of fn_ask_debt

CREATE FUNCTION public.ask_debt(p_id_join_table bigint, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'at the business, ask on the shop PC''s address', 'business', l.o_id_business);
  END IF;
  v := public.fn_ask_debt(l.o_id_business, l.o_id_staff, p_id_join_table, p_amount);
  PERFORM public.fn_log(l.o_id_business, 'debt_request', (v ->> 'id')::bigint, 'insert',
    pg_catalog.jsonb_build_object('id_join_table', p_id_join_table, 'amount', p_amount), l.o_id_staff, NULL);
  RETURN v;
END
$$;
ALTER FUNCTION public.ask_debt(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt(bigint, numeric) TO authenticated;

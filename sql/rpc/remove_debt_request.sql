-- remove_debt_request(p_id_debt_request bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): staff take a debt request back while the bill is open, waiting, confirmed or
--            denied (fn_remove_debt_request): a debt asked of the wrong guest never reaches their account.
-- INPUTS:    the request
-- OUTPUT:    {"id", "status": "removed"}
-- TABLES:    through fn_remove_debt_request; log (insert)
-- LOCKS:     business lock and staff row; the bill, then the request, FOR UPDATE (fn_remove_debt_request)
-- CHECKS:    permission 'take_payment'; not a hybrid business, whose shop PC removes it (HYBRID_READ_ONLY); those of
--            fn_remove_debt_request
-- CALLED BY: the staff app's Bill page (Close bill window), on the cloud
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, HYBRID_READ_ONLY, and those of fn_remove_debt_request

CREATE FUNCTION public.remove_debt_request(p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'at the business, remove it on the shop PC''s address', 'business', l.o_id_business);
  END IF;
  v := public.fn_remove_debt_request(l.o_id_business, p_id_debt_request);
  PERFORM public.fn_log(l.o_id_business, 'debt_request', p_id_debt_request, 'update',
    pg_catalog.jsonb_build_object('status', pg_catalog.jsonb_build_object('new_value', 'removed')), l.o_id_staff, NULL);
  RETURN v;
END
$$;
ALTER FUNCTION public.remove_debt_request(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_debt_request(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_debt_request(bigint) TO authenticated;

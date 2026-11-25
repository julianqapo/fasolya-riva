-- leave_table(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer taps "Leave table": ends their own open join at this business (chats deleted, open wish expired).
-- INPUTS:    the business
-- OUTPUT:    {"left": true or false}
-- TABLES:    customer (lock), join_table and the rest of fn_discharge_join_row
-- LOCKS:     the caller's customer row FOR UPDATE (0109, the row request_chat locks before reading a seat); the join row
--            (compare-and-set)
-- CHECKS:    a customer login (NO_PERMISSION); nothing to leave is not an error
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.leave_table(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  -- LOCK BEFORE READ (0109): the leaver's own row, the one request_chat locks before it reads a seat, so a chat asked at
  -- the same second waits and then sees the person gone
  PERFORM 1 FROM public.customer WHERE id = v_me FOR UPDATE;
  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NULL THEN RETURN pg_catalog.jsonb_build_object('left', false); END IF;
  PERFORM public.fn_discharge_join_row(p_id_business, v_id);
  RETURN pg_catalog.jsonb_build_object('left', true);
END
$$;
ALTER FUNCTION public.leave_table(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.leave_table(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.leave_table(bigint) TO authenticated;

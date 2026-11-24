-- remove_push_subscription(p_endpoint text, p_app text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Turns push off on this device for the logged-in person (hard delete on the SOFT-DELETE RULE's list).
-- INPUTS:    the endpoint, the app ('staff' | 'customer': one login can use both, ONE LOGIN TWO APPS RULE, 0080)
-- OUTPUT:    {"removed": true or false}
-- TABLES:    staff_push_subscription, customer_push_subscription (delete)
-- LOCKS:     none
-- CHECKS:    a staff login for 'staff', a customer login for 'customer'; a known app (INVALID_VALUE); only their own row
-- CALLED BY: both apps
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the person is taken from the login.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, CUSTOMER_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.remove_push_subscription(p_endpoint text, p_app text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_n integer; v_me uuid;
BEGIN
  IF p_app IS NULL OR p_app NOT IN ('staff', 'customer') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say which app: staff or customer', NULL, NULL);
  END IF;
  IF p_app = 'staff' THEN
    SELECT * INTO l FROM public.fn_staff_login(NULL);
    DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint AND id_business = l.o_id_business AND id_staff = l.o_id_staff;
  ELSE
    v_me := public.fn_customer_login();
    DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint AND id_customer = v_me;
  END IF;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.remove_push_subscription(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_push_subscription(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription(text, text) TO authenticated;

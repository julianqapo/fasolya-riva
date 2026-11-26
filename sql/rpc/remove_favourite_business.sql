-- remove_favourite_business(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer unpins a business (BUSINESS DIRECTORY RULE): hard delete, on the SOFT-DELETE RULE's list. Works for
--            a closed business too, so a customer can clean up their list.
-- INPUTS:    the business
-- OUTPUT:    {"is_favourite": false}
-- TABLES:    customer_favourite_business (delete)
-- LOCKS:     none (one DELETE of the caller's own row)
-- CHECKS:    a customer login (NO_PERMISSION, CUSTOMER_INACTIVE); the business is pinned by the caller (NOT_FOUND: the app
--            treats it as already unpinned, e.g. from another phone)
-- CALLED BY: the customer app (the pin button), through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND

CREATE FUNCTION public.remove_favourite_business(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();

  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me AND id_business = p_id_business;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s is not pinned', p_id_business), 'business', p_id_business);
  END IF;
  RETURN pg_catalog.jsonb_build_object('is_favourite', false);
END
$$;
ALTER FUNCTION public.remove_favourite_business(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_favourite_business(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_favourite_business(bigint) TO authenticated;

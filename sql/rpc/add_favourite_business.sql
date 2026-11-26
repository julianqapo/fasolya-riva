-- add_favourite_business(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer pins a business as a favourite (BUSINESS DIRECTORY RULE), so it comes first in their home list
--            and in every search. Pinning one already pinned changes nothing and answers the same, so a double tap or a
--            "Try again" after a lost reply is safe.
-- INPUTS:    the business
-- OUTPUT:    {"is_favourite": true}
-- TABLES:    customer, business (read), customer_favourite_business (insert)
-- LOCKS:     the caller's customer row FOR SHARE (an account deletion at the same second waits, or this waits for it and
--            then finds the account deleted), then the business row FOR SHARE (a close at the same second waits)
-- CHECKS:    a customer login with an account (NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND); the business exists (NOT_FOUND)
--            and is not closed (BUSINESS_CLOSED)
-- CALLED BY: the customer app (the pin button on a business page or a search result), through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND, BUSINESS_CLOSED

CREATE FUNCTION public.add_favourite_business(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_closed timestamptz;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  SELECT closed_at INTO v_closed FROM public.business WHERE id = p_id_business FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business); END IF;
  IF v_closed IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;
  INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (v_me, p_id_business)
  ON CONFLICT (id_customer, id_business) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('is_favourite', true);
END
$$;
ALTER FUNCTION public.add_favourite_business(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_favourite_business(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_favourite_business(bigint) TO authenticated;

-- fn_customer_login() RETURNS uuid
--
-- RUNS ON:   cloud only (customers only talk to the cloud), but it touches no cloud-only table,
--            so the file is installed on both and only the cloud's customer functions call it.
-- PURPOSE:   The first line of every customer function: the customer is auth.uid(), never an
--            input (CUSTOMER FROM LOGIN RULE). A staff or server login is refused, so a staff
--            token can never act as a customer.
-- INPUTS:    none
-- OUTPUT:    the customer's id (= auth.uid()).
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    a login with a uid and without staff or server claims (NO_PERMISSION).
-- CALLED BY: every customer function (checkout_order, join_reservation, chat, …).
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    NO_PERMISSION.

CREATE FUNCTION public.fn_customer_login()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR v_claims ? 'id_staff' OR v_claims ? 'login_kind' THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a customer login', NULL, NULL);
  END IF;
  RETURN v_uid;
END
$$;
ALTER FUNCTION public.fn_customer_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_login() FROM PUBLIC;

-- add_location(p_province text, p_city text, p_street text, p_unit_number text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer saves a delivery address for delivery orders.
-- INPUTS:    the values
-- OUTPUT:    {"id": the row}
-- TABLES:    customer_location (insert)
-- LOCKS:     none (an insert that depends on nothing)
-- CHECKS:    a customer login with an account (NOT_FOUND); the values given (INVALID_VALUE)
-- CALLED BY: customer settings, checkout
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.add_location(p_province text, p_city text, p_street text, p_unit_number text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.btrim(COALESCE(p_city, '')) = '' OR pg_catalog.btrim(COALESCE(p_street, '')) = '' THEN PERFORM public.fn_raise('INVALID_VALUE', 'fill in the required fields', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  INSERT INTO public.customer_location (id_customer, province, city, street, unit_number) VALUES (v_me, p_province, p_city, p_street, p_unit_number) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_location(text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_location(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_location(text, text, text, text) TO authenticated;

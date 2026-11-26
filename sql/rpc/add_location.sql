-- add_location(p_id_city bigint, p_street text, p_unit_number text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer saves a delivery address for delivery orders: the city picked from the city list (which gives
--            the province and country, CITY LIST RULE), the street, and the building or unit. (Replaced 0118: the city
--            and province were typed text.)
-- INPUTS:    the city picked; the street; the building or unit (may be empty)
-- OUTPUT:    {"id": the row}
-- TABLES:    city (read), customer_location (insert)
-- LOCKS:     none (an insert that depends on nothing: the city list never changes at runtime)
-- CHECKS:    a customer login with an account (NOT_FOUND); the city is on the list (NOT_FOUND); a street; texts of at most
--            200 characters (INVALID_VALUE)
-- CALLED BY: customer settings, checkout
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.add_location(p_id_city bigint, p_street text, p_unit_number text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.btrim(COALESCE(p_street, '')) = '' OR pg_catalog.char_length(p_street) > 200
     OR pg_catalog.char_length(COALESCE(p_unit_number, '')) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a street is required; street and unit have at most 200 characters', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  PERFORM 1 FROM public.city WHERE id = p_id_city;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('city %s is not on the list', p_id_city), 'city', p_id_city); END IF;
  INSERT INTO public.customer_location (id_customer, id_city, street, unit_number)
  VALUES (v_me, p_id_city, pg_catalog.btrim(p_street), NULLIF(pg_catalog.btrim(p_unit_number), '')) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_location(bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_location(bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_location(bigint, text, text) TO authenticated;

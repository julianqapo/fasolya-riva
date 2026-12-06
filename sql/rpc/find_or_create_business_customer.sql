-- find_or_create_business_customer(p_name text, p_phone_number text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Finds the business's customer with this phone, or adds one (BUSINESS_CUSTOMER — FIND OR CREATE). For
--            people without the app; an app customer is linked only from a debt request they confirmed (DEBT CONFIRMED FIRST
--            RULE, a cloud function).
-- INPUTS:    the name staff type; the phone (optional)
-- OUTPUT:    {"id": the row}
-- TABLES:    business_customer (read, insert), log
-- LOCKS:     business lock and staff row (two staff adding the same phone or name queue behind it); the UNIQUE phone and
--            name rules
-- CHECKS:    permission 'manage_customers'; a name of 1–200 characters (INVALID_VALUE); a phone already used finds that customer;
--            otherwise a name another active customer has, capitals ignored, is refused (CUSTOMER_NAME_TAKEN, CUSTOMER NAME
--            RULE, 0233): staff pick that one from the list, or type the full name
-- CALLED BY: customers page, closing a bill on debt
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, CUSTOMER_NAME_TAKEN

CREATE FUNCTION public.find_or_create_business_customer(p_name text, p_phone_number text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF NULLIF(pg_catalog.btrim(p_phone_number), '') IS NOT NULL THEN
    SELECT id INTO v_id FROM public.business_customer
     WHERE id_business = l.o_id_business AND phone_number = pg_catalog.btrim(p_phone_number) AND NOT is_deleted;
    IF FOUND THEN RETURN pg_catalog.jsonb_build_object('id', v_id, 'found', true); END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND NOT is_deleted
               AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(p_name))) THEN
    PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: pick them, or type the full name', 'business_customer', NULL);
  END IF;
  INSERT INTO public.business_customer (id_business, name, phone_number)
  VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(pg_catalog.btrim(p_phone_number), '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_business_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_business_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_business_customer(text, text) TO authenticated;

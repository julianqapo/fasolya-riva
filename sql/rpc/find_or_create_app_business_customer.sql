-- find_or_create_app_business_customer(p_id_join_table bigint, p_name text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cloud mode: staff pick an app customer from the bill's join list to give them credit (the replaced DEBT FROM JOIN
--            RULE). Finds or adds the business's customer row linked to that app account; the link comes from the join, never
--            typed. Since 0235 a debt on that row needs the customer's confirmed request (DEBT CONFIRMED FIRST RULE: close_bill
--            makes the row itself from the request); kept for a staff app still on an older version.
-- INPUTS:    the join (a customer who joined one of this business's bills); the full name staff type when the account's
--            name is already another customer's (0234; empty = the account's name)
-- OUTPUT:    {"id": the business customer}
-- TABLES:    join_table, customer (read), business_customer (read, insert)
-- LOCKS:     business lock and staff row; the UNIQUE (business, app customer) rule
-- CHECKS:    permission 'manage_customers'; the join is this business's (NOT_FOUND); a typed name of 1–200 characters
--            (INVALID_VALUE); a new row's name not another active customer's, capitals ignored (CUSTOMER_NAME_TAKEN, CUSTOMER
--            NAME RULE): staff then type the full name. Why: two app customers called Omar must not be two "Omar" in the list
-- CALLED BY: closing a bill on debt (cloud mode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, CUSTOMER_NAME_TAKEN

CREATE FUNCTION public.find_or_create_app_business_customer(p_id_join_table bigint, p_name text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  SELECT pg_catalog.jsonb_build_object('u', j.id_customer, 'n', COALESCE(c.name, c.nickname, 'App customer')) INTO v_old
    FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
   WHERE j.id_business = l.o_id_business AND j.id = p_id_join_table;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'join not found', 'join_table', p_id_join_table); END IF;
  SELECT id INTO v_id FROM public.business_customer WHERE id_business = l.o_id_business AND id_customer = (v_old ->> 'u')::uuid AND NOT is_deleted;
  IF v_id IS NULL THEN
    IF NULLIF(pg_catalog.btrim(p_name), '') IS NOT NULL THEN
      IF pg_catalog.char_length(pg_catalog.btrim(p_name)) > 200 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', 'join_table', p_id_join_table);
      END IF;
      v_old := pg_catalog.jsonb_set(v_old, '{n}', pg_catalog.to_jsonb(pg_catalog.btrim(p_name)));
    END IF;
    IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND NOT is_deleted
                 AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(v_old ->> 'n'))) THEN
      PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'join_table', p_id_join_table);
    END IF;
    INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (l.o_id_business, v_old ->> 'n', (v_old ->> 'u')::uuid) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('from_join', p_id_join_table), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_app_business_customer(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_app_business_customer(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_app_business_customer(bigint, text) TO authenticated;

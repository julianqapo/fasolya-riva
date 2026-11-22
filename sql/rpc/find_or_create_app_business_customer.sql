-- find_or_create_app_business_customer(p_id_join_table bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cloud mode: staff pick an app customer from the bill's join list to give them credit (DEBT FROM JOIN RULE). Finds or
--            adds the business's customer row linked to that app account; the link comes from the join, never typed.
-- INPUTS:    the join (a customer who joined one of this business's bills)
-- OUTPUT:    {"id": the business customer}
-- TABLES:    join_table, customer (read), business_customer (read, insert)
-- LOCKS:     business lock and staff row; the UNIQUE (business, app customer) rule
-- CHECKS:    permission 'manage_customers'; the join is this business's (NOT_FOUND)
-- CALLED BY: closing a bill on debt (cloud mode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.find_or_create_app_business_customer(p_id_join_table bigint)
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
    INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (l.o_id_business, v_old ->> 'n', (v_old ->> 'u')::uuid) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('from_join', p_id_join_table), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_app_business_customer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_app_business_customer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_app_business_customer(bigint) TO authenticated;

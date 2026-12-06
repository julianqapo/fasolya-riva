-- 0234_app_customer_full_name
--
-- RUNS ON: cloud
-- WHAT:    find_or_create_app_business_customer takes the full name staff type (p_name, last, DEFAULT NULL). An app
--          customer linked from a bill's join list gets the account's name as before; when another customer of the
--          business already has that name (capitals ignored), it is refused with CUSTOMER_NAME_TAKEN and staff type the
--          full name (CUSTOMER NAME RULE, 0233). No number is added to a name (owner, 2026-12-05).
-- WHY:     The account's name was copied as it was, so two app customers called Omar became two "Omar" in the list, and
--          with the rule of 0233 the second could not be linked at all.
-- SAFE:    The old input keeps its name and place and the new one has a default, so an app on the version before still
--          links (Going back).
-- MATCHES: sql/rpc/find_or_create_app_business_customer.sql; sql/RULES.md CUSTOMER NAME RULE
DROP FUNCTION public.find_or_create_app_business_customer(bigint);

-- rpc/find_or_create_app_business_customer.sql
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

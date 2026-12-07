-- update_business_customer(p_id_business_customer bigint, p_name text, p_phone_number text, p_note text,
--   p_is_active boolean, p_is_deleted boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Changes or removes one of the business's customers. Someone who still owes cannot be removed.
-- INPUTS:    the customer; name, phone, note, active, removed
-- OUTPUT:    {"id": the row}
-- TABLES:    business_customer (update), log
-- LOCKS:     business lock and staff row; the changed row FOR UPDATE
-- CHECKS:    permission 'manage_customers'; customer in this business (NOT_FOUND); a valid name, a phone not used by another (INVALID_VALUE); no debt
--            when removing (CUSTOMER_HAS_DEBT); a removed customer is never brought back (INVALID_VALUE); a name another
--            active customer has, capitals ignored, is refused unless this one is being removed (CUSTOMER_NAME_TAKEN, 0233)
-- CALLED BY: customers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, CUSTOMER_HAS_DEBT, CUSTOMER_NAME_TAKEN

CREATE FUNCTION public.update_business_customer(p_id_business_customer bigint, p_name text, p_phone_number text, p_note text,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.business_customer c
   WHERE c.id_business = l.o_id_business AND c.id = p_id_business_customer FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true))
     OR EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND phone_number = NULLIF(pg_catalog.btrim(p_phone_number), '')
                  AND NOT is_deleted AND id <> p_id_business_customer) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name and phone; a removed customer is not brought back', 'business_customer', p_id_business_customer);
  END IF;
  IF NOT COALESCE(p_is_deleted, (v_old ->> 'is_deleted')::boolean) AND EXISTS (SELECT 1 FROM public.business_customer
       WHERE id_business = l.o_id_business AND NOT is_deleted AND id <> p_id_business_customer
         AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(p_name))) THEN
    PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'business_customer', p_id_business_customer);
  END IF;
  IF COALESCE(p_is_deleted, false) AND (v_old ->> 'debt')::numeric > 0 THEN
    PERFORM public.fn_raise('CUSTOMER_HAS_DEBT', 'this customer still owes money', 'business_customer', p_id_business_customer);
  END IF;
  UPDATE public.business_customer SET name = pg_catalog.btrim(p_name), phone_number = NULLIF(pg_catalog.btrim(p_phone_number), ''), note = p_note,
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_business_customer;
  v_id := p_id_business_customer;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old - 'phone_number', 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) TO authenticated;

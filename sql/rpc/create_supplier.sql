-- create_supplier(p_request_key uuid, p_name text, p_email text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds a supplier; its zero summary rows per currency are made by trigger.
-- INPUTS:    p_request_key; its name; an optional email
-- OUTPUT:    {"id": the row}
-- TABLES:    supplier (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'receive_stock'; a name of 1–200 characters (INVALID_VALUE); no active supplier with that email, capitals ignored
--            (EMAIL_TAKEN, LOOK-ALIKE NAME RULE)
-- CALLED BY: suppliers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, EMAIL_TAKEN, REQUEST_KEY_*

CREATE FUNCTION public.create_supplier(p_request_key uuid, p_name text, p_email text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_supplier', pg_catalog.jsonb_build_object('n', p_name, 'e', p_email));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND pg_catalog.lower(email) = pg_catalog.lower(p_email) AND NOT is_deleted) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', NULL);
  END IF;
  INSERT INTO public.supplier (id_business, name, email) VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(p_email, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_supplier(uuid, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_supplier(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_supplier(uuid, text, text) TO authenticated;

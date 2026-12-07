-- create_expenditure_type(p_request_key uuid, p_name text) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds a kind of expense (rent, electricity).
-- INPUTS:    p_request_key; its name
-- OUTPUT:    {"id": the row}
-- TABLES:    expenditure_type (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'expenses'; a name of 1–200 characters not used by another active type (INVALID_VALUE)
-- CALLED BY: expenses page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, REQUEST_KEY_*

CREATE FUNCTION public.create_expenditure_type(p_request_key uuid, p_name text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_expenditure_type', pg_catalog.jsonb_build_object('n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR EXISTS (SELECT 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND name = pg_catalog.btrim(p_name) AND NOT is_deleted) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new name of 1 to 200 characters', NULL, NULL);
  END IF;
  INSERT INTO public.expenditure_type (id_business, name) VALUES (l.o_id_business, pg_catalog.btrim(p_name)) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure_type', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_expenditure_type(uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_expenditure_type(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_expenditure_type(uuid, text) TO authenticated;

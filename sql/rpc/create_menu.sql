-- create_menu(p_request_key uuid, p_name jsonb) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds a menu section that prints its own tickets (kitchen, bar).
-- INPUTS:    p_request_key; its name in en, ar, syr, ku
-- OUTPUT:    {"id": the row}
-- TABLES:    menu (insert), log
-- LOCKS:     business lock and staff row, request_key; nothing more: it only adds a row (the business lock keeps two
--            adds in order)
-- CHECKS:    permission 'manage_menu'; a name of exactly the four languages, each text of at most 120 characters (INVALID_VALUE, fn_name_valid, 0193), filled in at least one (NAME_REQUIRED,
--            NAME FILLED RULE, 0123; trg_menu_guard holds it in the table too)
-- CALLED BY: menu page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, NAME_REQUIRED, REQUEST_KEY_*

CREATE FUNCTION public.create_menu(p_request_key uuid, p_name jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_menu', pg_catalog.jsonb_build_object('n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  INSERT INTO public.menu (id_business, name) VALUES (l.o_id_business, p_name) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_menu(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_menu(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_menu(uuid, jsonb) TO authenticated;

-- remove_menu_printer(p_id_menu_printer bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Stops a printer printing a section (a hard delete on the SOFT-DELETE RULE's list).
-- INPUTS:    the mapping row
-- OUTPUT:    {"id": the row}
-- TABLES:    menu_printer (delete), log
-- LOCKS:     business lock and staff row; the row is removed in one statement (DELETE … RETURNING)
-- CHECKS:    permission 'manage_printers'; the row is in this business (NOT_FOUND)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND

CREATE FUNCTION public.remove_menu_printer(p_id_menu_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');

  DELETE FROM public.menu_printer WHERE id_business = l.o_id_business AND id = p_id_menu_printer RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'printer mapping not found', 'menu_printer', p_id_menu_printer); END IF;
  PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.remove_menu_printer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_menu_printer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_menu_printer(bigint) TO authenticated;

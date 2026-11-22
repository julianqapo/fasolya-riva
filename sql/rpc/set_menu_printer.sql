-- set_menu_printer(p_id_menu bigint, p_printer_name text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Makes a printer print a menu section's tickets.
-- INPUTS:    the section; the printer's name as the local server lists it
-- OUTPUT:    {"id": the row}
-- TABLES:    menu (read), menu_printer (insert), log
-- LOCKS:     business lock and staff row; the UNIQUE (section, printer) rule
-- CHECKS:    permission 'manage_printers'; section in this business (NOT_FOUND); a printer name (INVALID_VALUE)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.set_menu_printer(p_id_menu bigint, p_printer_name text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');

  IF pg_catalog.btrim(COALESCE(p_printer_name, '')) = '' THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose a printer', NULL, NULL); END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  INSERT INTO public.menu_printer (id_business, id_menu, printer_name) VALUES (l.o_id_business, p_id_menu, p_printer_name)
  ON CONFLICT (id_business, id_menu, printer_name) DO UPDATE SET printer_name = EXCLUDED.printer_name RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'insert', pg_catalog.jsonb_build_object('id_menu', p_id_menu, 'printer_name', p_printer_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_menu_printer(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_menu_printer(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_menu_printer(bigint, text) TO authenticated;

-- set_menu_printer(p_id_menu bigint, p_id_printer bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Makes a printer print a menu section's tickets (PRINTER RULE).
-- INPUTS:    the section; the printer (a printer row: set_printer names it first)
-- OUTPUT:    {"id": the row}
-- TABLES:    menu, printer (read), menu_printer (insert), log
-- LOCKS:     business lock and staff row; the section's and the printer's rows FOR SHARE; the UNIQUE (section, printer) rule
-- CHECKS:    permission 'manage_printers'; the section and the printer are in this business (NOT_FOUND)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND

CREATE FUNCTION public.set_menu_printer(p_id_menu bigint, p_id_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  SELECT name INTO v_name FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer FOR SHARE;
  IF v_name IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('printer %s not found', p_id_printer), 'printer', p_id_printer); END IF;
  INSERT INTO public.menu_printer (id_business, id_menu, id_printer) VALUES (l.o_id_business, p_id_menu, p_id_printer)
  ON CONFLICT (id_business, id_menu, id_printer) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN   -- already set (another tablet, or a "Try again"): nothing to change or log
    SELECT id INTO v_id FROM public.menu_printer WHERE id_business = l.o_id_business AND id_menu = p_id_menu AND id_printer = p_id_printer;
  ELSE
    PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'insert', pg_catalog.jsonb_build_object('id_menu', p_id_menu, 'printer', v_name), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_menu_printer(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_menu_printer(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_menu_printer(bigint, bigint) TO authenticated;

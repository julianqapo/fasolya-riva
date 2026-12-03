-- set_printer(p_hardware_id text, p_name text, p_paper_mm integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   PRINTER RULE: names a printer the shop PC found and says how wide its paper is, or changes them. One function for
--            both, so two tablets naming the same printer at the same moment make one printer.
-- INPUTS:    the printer picked, by the number it keeps from the factory (as the shop PC lists it); its name; its paper, 58 or
--            80 mm
-- OUTPUT:    {"id": the printer}
-- TABLES:    printer (insert or update), log
-- LOCKS:     business lock and staff row; the printer's row FOR UPDATE; the UNIQUE (business, hardware_id) and (business, name)
-- CHECKS:    permission 'manage_printers'; a hardware id of the right shape, a name of 1 to 60 characters and 58 or 80
--            (INVALID_VALUE); no other printer with that name, capitals ignored (PRINTER_NAME_TAKEN)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE, PRINTER_NAME_TAKEN

CREATE FUNCTION public.set_printer(p_hardware_id text, p_name text, p_paper_mm integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text := pg_catalog.btrim(COALESCE(p_name, '')); v_old public.printer; v_id bigint; v_changes jsonb := '{}'::jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  IF COALESCE(p_hardware_id, '') !~ '^(net|usb):[A-Za-z0-9._:-]+$' OR pg_catalog.char_length(p_hardware_id) > 100
     OR pg_catalog.char_length(v_name) NOT BETWEEN 1 AND 60 OR p_paper_mm IS NULL OR p_paper_mm NOT IN (58, 80) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a printer the shop PC found, a name of 1 to 60 characters, and 58 or 80 mm paper', 'printer', NULL);
  END IF;
  SELECT * INTO v_old FROM public.printer WHERE id_business = l.o_id_business AND hardware_id = p_hardware_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.printer WHERE id_business = l.o_id_business AND hardware_id <> p_hardware_id
              AND pg_catalog.lower(name) = pg_catalog.lower(v_name)) THEN
    PERFORM public.fn_raise('PRINTER_NAME_TAKEN', pg_catalog.format('another printer is already called %s', v_name), 'printer', v_old.id);
  END IF;
  IF v_old.id IS NULL THEN
    INSERT INTO public.printer (id_business, hardware_id, name, paper_mm) VALUES (l.o_id_business, p_hardware_id, v_name, p_paper_mm) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'insert', pg_catalog.jsonb_build_object('name', v_name, 'paper_mm', p_paper_mm), l.o_id_staff, NULL);
  ELSE
    v_id := v_old.id;
    IF v_old.name <> v_name THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('name', pg_catalog.jsonb_build_object('old_value', v_old.name, 'new_value', v_name));
    END IF;
    IF v_old.paper_mm <> p_paper_mm THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('paper_mm', pg_catalog.jsonb_build_object('old_value', v_old.paper_mm, 'new_value', p_paper_mm));
    END IF;
    IF v_changes <> '{}'::jsonb THEN   -- "Try again" after a lost answer changes nothing and logs nothing
      UPDATE public.printer SET name = v_name, paper_mm = p_paper_mm WHERE id_business = l.o_id_business AND id = v_id;
      PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'update', v_changes, l.o_id_staff, NULL);
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_printer(text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_printer(text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_printer(text, text, integer) TO authenticated;

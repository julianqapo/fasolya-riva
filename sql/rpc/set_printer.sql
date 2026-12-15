-- set_printer(p_hardware_id text, p_name text, p_paper_mm integer, p_prints_bills boolean DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   PRINTER RULE: names a printer the shop PC found and says how wide its paper is, or changes them. One function for
--            both, so two tablets naming the same printer at the same moment make one printer.
--            BILL PRINT RULE (0241): it also makes the printer the bills printer, or stops it. Switching one on switches the old
--            one off in the same step (one bills printer per business). Switching the last one off drops what waited to
--            print (bills and receipts): with no bills printer nothing waits, so one chosen next month never prints this
--            month's bills. Moving the job to another printer keeps what waits: the new one prints it.
-- INPUTS:    the printer picked, by the number it keeps from the factory (as the shop PC lists it); its name; its paper, 58 or
--            80 mm; whether it prints bills (empty: as it is; a new printer: no). Why empty is allowed: a shop PC or tablet
--            one version back sends no such input, and must not switch the bills printer off.
--            A printer named for the first time prints cancellations as the business's other printers do (0337, CANCEL TICKET
--            RULE: one switch for the whole business; none yet: on).
-- OUTPUT:    {"id": the printer}
-- TABLES:    printer (insert or update), reservation (update: the print waits, when the last bills printer stops), log
-- LOCKS:     business lock and staff row; the printer's row and the bills printer's row FOR UPDATE, in id order; the UNIQUE
--            (business, hardware_id), (business, name) and (business) WHERE prints_bills; the waiting bills, in one UPDATE
-- CHECKS:    permission 'manage_printers'; a hardware id of the right shape, a name of 1 to 60 characters and 58 or 80
--            (INVALID_VALUE); no other printer with that name, capitals ignored (PRINTER_NAME_TAKEN)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE, PRINTER_NAME_TAKEN

CREATE FUNCTION public.set_printer(p_hardware_id text, p_name text, p_paper_mm integer, p_prints_bills boolean DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text := pg_catalog.btrim(COALESCE(p_name, '')); v_old public.printer; v_id bigint; v_changes jsonb := '{}'::jsonb;
        v_bills boolean; v_other public.printer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  IF COALESCE(p_hardware_id, '') !~ '^(net|usb):[A-Za-z0-9._:-]+$' OR pg_catalog.char_length(p_hardware_id) > 100
     OR pg_catalog.char_length(v_name) NOT BETWEEN 1 AND 60 OR p_paper_mm IS NULL OR p_paper_mm NOT IN (58, 80) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a printer the shop PC found, a name of 1 to 60 characters, and 58 or 80 mm paper', 'printer', NULL);
  END IF;
  -- this printer and the bills printer, locked in id order, so two tablets moving the bills job at once never deadlock
  PERFORM 1 FROM public.printer WHERE id_business = l.o_id_business AND (hardware_id = p_hardware_id OR prints_bills) ORDER BY id FOR UPDATE;
  SELECT * INTO v_old FROM public.printer WHERE id_business = l.o_id_business AND hardware_id = p_hardware_id;
  IF EXISTS (SELECT 1 FROM public.printer WHERE id_business = l.o_id_business AND hardware_id <> p_hardware_id
              AND pg_catalog.lower(name) = pg_catalog.lower(v_name)) THEN
    PERFORM public.fn_raise('PRINTER_NAME_TAKEN', pg_catalog.format('another printer is already called %s', v_name), 'printer', v_old.id);
  END IF;
  v_bills := COALESCE(p_prints_bills, v_old.prints_bills, false);
  -- one bills printer: the old one stops first, so the UNIQUE never sees two (and the sync sends them in that order)
  IF v_bills THEN
    SELECT * INTO v_other FROM public.printer WHERE id_business = l.o_id_business AND prints_bills AND hardware_id <> p_hardware_id;
    IF v_other.id IS NOT NULL THEN
      UPDATE public.printer SET prints_bills = false WHERE id_business = l.o_id_business AND id = v_other.id;
      PERFORM public.fn_log(l.o_id_business, 'printer', v_other.id, 'update',
        pg_catalog.jsonb_build_object('prints_bills', pg_catalog.jsonb_build_object('old_value', true, 'new_value', false)), l.o_id_staff, NULL);
    END IF;
  ELSIF COALESCE(v_old.prints_bills, false) THEN
    -- the last bills printer stops: nothing waits for it any more
    UPDATE public.reservation SET bill_print_at = NULL, receipt_print_at = NULL
     WHERE id_business = l.o_id_business AND (bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL);
  END IF;
  IF v_old.id IS NULL THEN
    INSERT INTO public.printer (id_business, hardware_id, name, paper_mm, prints_bills, print_cancelled)
      VALUES (l.o_id_business, p_hardware_id, v_name, p_paper_mm, v_bills,
              COALESCE((SELECT pg_catalog.bool_and(print_cancelled) FROM public.printer WHERE id_business = l.o_id_business), true)) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'insert', pg_catalog.jsonb_build_object('name', v_name, 'paper_mm', p_paper_mm, 'prints_bills', v_bills), l.o_id_staff, NULL);
  ELSE
    v_id := v_old.id;
    IF v_old.name <> v_name THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('name', pg_catalog.jsonb_build_object('old_value', v_old.name, 'new_value', v_name));
    END IF;
    IF v_old.paper_mm <> p_paper_mm THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('paper_mm', pg_catalog.jsonb_build_object('old_value', v_old.paper_mm, 'new_value', p_paper_mm));
    END IF;
    IF v_old.prints_bills <> v_bills THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('prints_bills', pg_catalog.jsonb_build_object('old_value', v_old.prints_bills, 'new_value', v_bills));
    END IF;
    IF v_changes <> '{}'::jsonb THEN   -- "Try again" after a lost answer changes nothing and logs nothing
      UPDATE public.printer SET name = v_name, paper_mm = p_paper_mm, prints_bills = v_bills WHERE id_business = l.o_id_business AND id = v_id;
      PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'update', v_changes, l.o_id_staff, NULL);
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_printer(text, text, integer, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_printer(text, text, integer, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_printer(text, text, integer, boolean) TO authenticated;

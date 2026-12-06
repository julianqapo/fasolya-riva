-- remove_printer(p_id_printer bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   "Forget it" (PRINTER RULE): removes a printer and stops every section it prints, in one step (a hard delete on
--            the SOFT-DELETE RULE's list). The shop PC may find it again; then it is listed with no name.
--            Why one step: the page used to stop its sections one call at a time, so a lost connection halfway left half of
--            them printing on a printer the shop no longer has.
--            The bills printer forgotten (BILL PRINT RULE, 0241): what waited to print is dropped, as when it stops printing
--            bills (set_printer).
-- INPUTS:    the printer
-- OUTPUT:    {"id": the printer}
-- TABLES:    printer (delete), menu_printer (delete), reservation (update: the print waits, when it printed bills), log
-- LOCKS:     business lock and staff row; the printer's row FOR UPDATE, before its sections; the waiting bills, in one UPDATE
-- CHECKS:    permission 'manage_printers'; the printer is in this business (NOT_FOUND)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND

CREATE FUNCTION public.remove_printer(p_id_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text; v_bills boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  SELECT name, prints_bills INTO v_name, v_bills FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer FOR UPDATE;
  IF v_name IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'printer not found', 'printer', p_id_printer); END IF;
  DELETE FROM public.menu_printer WHERE id_business = l.o_id_business AND id_printer = p_id_printer;
  DELETE FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer;
  IF v_bills THEN
    UPDATE public.reservation SET bill_print_at = NULL, receipt_print_at = NULL
     WHERE id_business = l.o_id_business AND (bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'printer', p_id_printer, 'delete', pg_catalog.jsonb_build_object('name', v_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_printer);
END
$$;
ALTER FUNCTION public.remove_printer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_printer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_printer(bigint) TO authenticated;

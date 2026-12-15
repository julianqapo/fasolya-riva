-- set_print_cancelled(p_on boolean) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   CANCEL TICKET RULE (0337): the business's one switch on the Printers page, "Print cancelled dishes": on, a dish
--            cancelled after its ticket printed prints a "cancelled" ticket on its section's printers; off, nothing prints.
--            It sets printer.print_cancelled on every printer of the business at once (a printer named later takes the same,
--            set_printer). Turning it on never prints cancellations made while it was off: the cancel trigger decides at the
--            moment of cancelling (fn_reservation_order_cancel_ticket). Turning it off drops a "cancelled" ticket already
--            waiting: no printer is listed for it any more (fn_print_jobs), and the print worker only marks it.
--            Why on the printers and not the business row: the printers are synced, so a hybrid PC's choice reaches the
--            cloud's copy too; the business row is not.
-- INPUTS:    on or off
-- OUTPUT:    {"print_cancelled": the switch now, "printers": how many printers it set}
-- TABLES:    printer (update), log (insert, once per printer that changed)
-- LOCKS:     business lock and staff row (fn_staff_login: two tablets switching it at once wait in turn); the printers by the UPDATE
-- CHECKS:    permission 'manage_printers'; on or off given (INVALID_VALUE)
-- CALLED BY: printers page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.set_print_cancelled(p_on boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_n integer := 0;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  IF p_on IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose on or off', 'printer', NULL); END IF;
  FOR v_id IN UPDATE public.printer SET print_cancelled = p_on
               WHERE id_business = l.o_id_business AND print_cancelled IS DISTINCT FROM p_on RETURNING id LOOP
    PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'update', pg_catalog.jsonb_build_object('print_cancelled', p_on), l.o_id_staff, NULL);
    v_n := v_n + 1;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('print_cancelled', p_on, 'printers', v_n);
END
$$;
ALTER FUNCTION public.set_print_cancelled(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_print_cancelled(boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_print_cancelled(boolean) TO authenticated;

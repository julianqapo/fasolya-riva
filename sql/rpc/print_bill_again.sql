-- print_bill_again(p_id_reservation bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   BILL PRINT RULE: "Print" on the Bill page: the bill again while it is open, the receipt again once it is closed,
--            on the bills printer. A bill or receipt that already waits keeps its place and prints once.
--            Why: the paper got wet, the customer wants a second copy, or the printer was off when they asked.
-- INPUTS:    the bill
-- OUTPUT:    {"kind": "bill" | "receipt"}
-- TABLES:    reservation (update bill_print_at or receipt_print_at), printer (read), log
-- LOCKS:     business lock and staff row (fn_staff_login); the bill FOR UPDATE (LOCK BEFORE READ: a close at the same moment
--            turns a bill into a receipt)
-- CHECKS:    a staff login (any staff: it only prints what the Bill page already shows); the bill in this business
--            (NOT_FOUND); a printer prints bills (NO_BILL_PRINTER)
-- RECORD:    a Log row on the bill ({"print_again": "bill" | "receipt"}). Why: a receipt printed twice can be handed to a
--            second customer as if paid; the owner sees who printed it.
-- CALLED BY: the Bill page (apps/staff/app/(restaurant)/bill/)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND, NO_BILL_PRINTER, HYBRID_READ_ONLY

CREATE FUNCTION public.print_bill_again(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_kind text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF v_closed IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF NOT EXISTS (SELECT 1 FROM public.printer WHERE id_business = l.o_id_business AND prints_bills) THEN
    PERFORM public.fn_raise('NO_BILL_PRINTER', 'no printer prints bills: choose one on the Printers page', 'reservation', p_id_reservation);
  END IF;
  v_kind := CASE WHEN v_closed THEN 'receipt' ELSE 'bill' END;
  UPDATE public.reservation
     SET bill_print_at = CASE WHEN v_closed THEN bill_print_at ELSE COALESCE(bill_print_at, pg_catalog.now()) END,
         receipt_print_at = CASE WHEN v_closed THEN COALESCE(receipt_print_at, pg_catalog.now()) ELSE receipt_print_at END
   WHERE id_business = l.o_id_business AND id = p_id_reservation;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update',
    pg_catalog.jsonb_build_object('print_again', v_kind), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('kind', v_kind);
END
$$;
ALTER FUNCTION public.print_bill_again(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.print_bill_again(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.print_bill_again(bigint) TO authenticated;

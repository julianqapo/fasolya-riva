-- list_print_problems() RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Printing (CLAUDE.md section 2): "Printer problem: table 5's order didn't print" on staff screens. The bills
--            with a line still not printed one minute after it was added, whose menu section has a printer (a section
--            with none prints nowhere on purpose, and the Printers page already says so), cancelled lines left out; at
--            most 5, oldest first.
--            Why: a ticket the printer never took (paper out, printer off) means a dish billed but never cooked; nobody in
--            the kitchen notices a ticket that never came.
--            Also a bill or receipt still waiting for the bills printer one minute after it was asked for (BILL PRINT RULE,
--            0241): "Printer problem: table 5's bill didn't print". Why: the customer waits for a paper that never comes.
-- INPUTS:    none (the business from the login)
-- OUTPUT:    {"total": problems, "bills": [{"id_reservation", "place", "order_type", "since", "what": "order" | "bill" | "receipt"}]}
--            (a bill whose order and whose receipt both wait is listed twice, once for each)
-- TABLES:    reservation_order, reservation, place, menu_printer, printer (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login)
-- CALLED BY: the staff app, on every signed-in screen (apps/staff/app/print-problem.tsx)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Reads only.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN

CREATE FUNCTION public.list_print_problems()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  WITH late AS (
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS since, 'order' AS what
      FROM public.reservation_order o
     WHERE o.id_business = l.o_id_business AND NOT o.is_printed AND NOT o.is_deleted AND o.parent_order_id IS NULL
       AND o.created_at < pg_catalog.now() - interval '1 minute'
       AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)
     GROUP BY o.id_reservation
    UNION ALL
    SELECT r.id, COALESCE(r.receipt_print_at, r.bill_print_at), CASE WHEN r.receipt_print_at IS NOT NULL THEN 'receipt' ELSE 'bill' END
      FROM public.reservation r
     WHERE r.id_business = l.o_id_business AND COALESCE(r.receipt_print_at, r.bill_print_at) < pg_catalog.now() - interval '1 minute'
       AND EXISTS (SELECT 1 FROM public.printer p WHERE p.id_business = r.id_business AND p.prints_bills)
  )
  SELECT pg_catalog.jsonb_build_object('total', (SELECT pg_catalog.count(*) FROM late),
    'bills', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', x.id_reservation, 'place', x.number,
      'order_type', x.order_type, 'since', x.since, 'what', x.what) ORDER BY x.since)
      FROM (SELECT late.*, pl.number, r.order_type FROM late
              JOIN public.reservation r ON r.id_business = l.o_id_business AND r.id = late.id_reservation
              LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
             ORDER BY late.since LIMIT 5) x), '[]'::jsonb))
    INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_print_problems() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_print_problems() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_print_problems() TO authenticated;

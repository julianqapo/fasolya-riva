-- fn_print_jobs(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   PRINT TICKET RULE: what the print worker prints next: every bill with parent lines not printed yet
--            (is_printed = false, parent_order_id IS NULL) whose menu section prints on a printer, oldest first, all of
--            them (0217), each line with its dish's names, full quantity (SPLIT-PRINTING RULE: the parent's own plus its
--            split children's, 0249), note, customer number,
--            where a gift is served, who sent it, the printers its menu section prints on (menu_printer → printer: each with the number the shop PC knows it by, its
--            name and its paper, PRINTER RULE) and whether it was cancelled before it printed (then it
--            prints nothing and is only marked). The worker prints one ticket per bill and per printer, then marks the
--            lines (mark_lines_printed).
--            CANCEL TICKET RULE (0337): also every line cancelled after it printed that waits for its "cancelled" ticket
--            (is_cancel_printed = false): "cancel_ticket": true, its printers only those that print cancellations. The
--            worker prints it as its own ticket headed "Cancelled", then marks it like any line.
--            Each printer also says whether it prints cancellations ("print_cancelled", 0405). Why: a line cancelled after a
--            printer took its ticket but before it could be marked (the mark failed) is listed "cancelled", since the
--            database never learned it printed; the worker, which knows, prints its "Cancelled" ticket itself (print.ts) and
--            must still respect the switch. Example: table 5's burger printed, the internet dropped, the waiter cancelled it.
--            A line whose section has no printer is never listed (0201). Why: it is never printed, so it stayed "not
--            printed" for good, and while the list stopped at 20 bills, 20 such bills kept everything new out of it. Example:
--            Riva's cold drinks have no printer; after 20 tables with a Pepsi, table 21's grill never reached the kitchen.
--            Such lines are marked printed once their bill is closed, by the 7 am step (fn_mark_closed_bills_printed).
--            No limit (0217). Why: one printer that is off keeps its bills on the list, and only the worker knows which printer
--            took what; it takes 20 tickets per printer a round itself. Example: the bar's printer is out of paper; after 20
--            tables with a cocktail the list was those 20 again and again, and the kitchen's next grill never printed. The
--            list stays short by itself: the 7 am step marks closed bills printed.
--            The quantity adds the split children here (0249). Why: the parent holds only its first batch's part, and the
--            worker printed it as it came. Example: 9 colas taken from a batch with 3 left and a new one printed "Cola × 3";
--            the bar brought 3 while the bill charged 9.
-- INPUTS:    the business (from the caller: the shop PC's own, or the server login's on the cloud)
-- OUTPUT:    [{"id_reservation", "place", "order_type", "lines": [{"id", "product", "quantity", "note", "customer_number",
--            "gift_place", "waiter", "printers": [{"hardware_id", "name", "paper_mm", "print_cancelled"}], "cancelled", "cancel_ticket",
--            "created_at"}]}]
-- TABLES:    reservation_order, reservation, place, product, staff, menu_printer, printer (read)
-- LOCKS:     none: a read; marking is compare-and-set (mark_lines_printed: … AND (NOT is_printed OR NOT is_cancel_printed))
-- CHECKS:    none (internal)
-- CALLED BY: list_print_jobs (the shop PC's own role), list_print_jobs_cloud (cloud mode with a shop PC)
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH bills AS (
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS first_at
      FROM public.reservation_order o
     WHERE o.id_business = p_id_business AND (NOT o.is_printed OR NOT o.is_cancel_printed) AND o.parent_order_id IS NULL
       AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)
     GROUP BY o.id_reservation
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', r.id, 'place', pl.number, 'order_type', r.order_type,
    'lines', (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'product', p.name, 'quantity', o.quantity + COALESCE((SELECT pg_catalog.sum(c.quantity) FROM public.reservation_order c
                                                                                   WHERE c.id_business = o.id_business AND c.parent_order_id = o.id), 0), 'note', o.note,
                'customer_number', o.customer_number, 'waiter', st.username, 'cancelled', o.is_deleted AND o.is_cancel_printed,
                'cancel_ticket', NOT o.is_cancel_printed, 'created_at', o.created_at,
                'gift_place', (SELECT gp.number FROM public.reservation gr JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
                                WHERE gr.id_business = o.id_business AND gr.id = o.id_reservation_gift_receiver),
                'printers', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('hardware_id', pr.hardware_id, 'name', pr.name,
                                              'paper_mm', pr.paper_mm,
                                              'print_cancelled', pr.print_cancelled) ORDER BY pr.id)
                                        FROM public.menu_printer mp JOIN public.printer pr ON pr.id_business = mp.id_business AND pr.id = mp.id_printer
                                       WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu
                                         AND (o.is_cancel_printed OR pr.print_cancelled)), '[]'::jsonb)) ORDER BY o.id)
                FROM public.reservation_order o
                JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
                LEFT JOIN public.staff st ON st.id_business = o.id_business AND st.id = o.id_staff
               WHERE o.id_business = p_id_business AND o.id_reservation = r.id AND (NOT o.is_printed OR NOT o.is_cancel_printed)
                 AND o.parent_order_id IS NULL
                 AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)))
    ORDER BY b.first_at, r.id), '[]'::jsonb)
    FROM bills b
    JOIN public.reservation r ON r.id_business = p_id_business AND r.id = b.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
$$;
ALTER FUNCTION public.fn_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_print_jobs(bigint) FROM PUBLIC;

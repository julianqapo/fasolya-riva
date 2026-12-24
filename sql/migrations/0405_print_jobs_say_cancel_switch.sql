-- 0405_print_jobs_say_cancel_switch
--
-- RUNS ON: both
-- WHAT:    fn_print_jobs gives each printer of a line its "print cancelled dishes" switch too (printer.print_cancelled), next to
--          its factory number, name and paper. Nothing else changes: the same lines, the same printers, the same order.
-- WHY:     A dish cancelled after a printer took its ticket but before the line could be marked printed (the mark failed: the
--          internet dropped) is listed as "cancelled before it printed", because the database never learned it printed. The print
--          worker knows which printers took it and now prints their "Cancelled" ticket itself (shop-pc/server/src/printing/print.ts,
--          review 2026-12-23); it needs the switch to keep CANCEL TICKET RULE's "off means nothing more prints". Example: table
--          5's burger prints, marking fails, the waiter cancels it; before, nothing printed and the kitchen cooked it.
-- SAFE:    A read function, one more key in its answer; no table, input or grant changes. A print worker that does not know the
--          key ignores it.
-- MATCHES: sql/rpc/fn_print_jobs.sql

CREATE OR REPLACE FUNCTION public.fn_print_jobs(p_id_business bigint)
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

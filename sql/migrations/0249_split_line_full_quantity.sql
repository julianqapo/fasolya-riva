-- 0249_split_line_full_quantity
--
-- RUNS ON: both
-- WHAT:    fn_print_jobs gives each line's full quantity: the parent's own plus its split children's
--          (parent_order_id = the parent). Nothing else in it changes.
-- WHY:     SPLIT-PRINTING RULE: a sale taken from two batches is a parent row (the first batch's part) and a child row per
--          other batch; only the parent goes to the printer. The list gave the parent's own quantity, and the print worker
--          printed it as it came, so the kitchen ticket showed only the first batch's part. Example: Riva's last 3 colas
--          are in an old batch and 6 in a new one; table 4 orders 9; the bar's ticket says "Cola × 3", the bar brings 3,
--          and the bill charges 9.
-- SAFE:    Same inputs, same output shape; only the quantity of a split line grows to what the bill already charges.
--          No table changes; no row is touched by the migration itself.
-- MATCHES: sql/rpc/fn_print_jobs.sql

-- rpc/fn_print_jobs.sql
CREATE OR REPLACE FUNCTION public.fn_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH bills AS (
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS first_at
      FROM public.reservation_order o
     WHERE o.id_business = p_id_business AND NOT o.is_printed AND o.parent_order_id IS NULL
       AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)
     GROUP BY o.id_reservation
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', r.id, 'place', pl.number, 'order_type', r.order_type,
    'lines', (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'product', p.name, 'quantity', o.quantity + COALESCE((SELECT pg_catalog.sum(c.quantity) FROM public.reservation_order c
                                                                                   WHERE c.id_business = o.id_business AND c.parent_order_id = o.id), 0), 'note', o.note,
                'customer_number', o.customer_number, 'waiter', st.username, 'cancelled', o.is_deleted, 'created_at', o.created_at,
                'gift_place', (SELECT gp.number FROM public.reservation gr JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
                                WHERE gr.id_business = o.id_business AND gr.id = o.id_reservation_gift_receiver),
                'printers', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('hardware_id', pr.hardware_id, 'name', pr.name,
                                              'paper_mm', pr.paper_mm) ORDER BY pr.id)
                                        FROM public.menu_printer mp JOIN public.printer pr ON pr.id_business = mp.id_business AND pr.id = mp.id_printer
                                       WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu), '[]'::jsonb)) ORDER BY o.id)
                FROM public.reservation_order o
                JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
                LEFT JOIN public.staff st ON st.id_business = o.id_business AND st.id = o.id_staff
               WHERE o.id_business = p_id_business AND o.id_reservation = r.id AND NOT o.is_printed AND o.parent_order_id IS NULL
                 AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)))
    ORDER BY b.first_at, r.id), '[]'::jsonb)
    FROM bills b
    JOIN public.reservation r ON r.id_business = p_id_business AND r.id = b.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
$$;
ALTER FUNCTION public.fn_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_print_jobs(bigint) FROM PUBLIC;

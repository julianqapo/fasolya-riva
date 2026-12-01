-- 0177_print_jobs
--
-- RUNS ON: both
-- WHAT:    fn_print_jobs (what to print next, by bill, each line with its printers), list_print_jobs (the shop PC's own
--          role reads it) and list_print_problems (staff screens: "Printer problem: table 5's order didn't print").
-- WHY:     Nothing printed: no worker read the lines waiting for a printer, and no screen said a ticket never printed.
--          Example: Send with chicken and beef (kitchen) and a cola (bar) prints one ticket on each printer; with the
--          kitchen printer out of paper, every staff screen says table 5's order didn't print.
-- MATCHES: sql/rpc/fn_print_jobs.sql, sql/rpc/list_print_jobs.sql, sql/rpc/list_print_problems.sql; sql/RULES.md PRINT TICKET RULE
CREATE FUNCTION public.fn_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH bills AS (
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS first_at
      FROM public.reservation_order o
     WHERE o.id_business = p_id_business AND NOT o.is_printed AND o.parent_order_id IS NULL
     GROUP BY o.id_reservation ORDER BY 2 LIMIT 20
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', r.id, 'place', pl.number, 'order_type', r.order_type,
    'lines', (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'product', p.name, 'quantity', o.quantity, 'note', o.note,
                'customer_number', o.customer_number, 'waiter', st.username, 'cancelled', o.is_deleted, 'created_at', o.created_at,
                'gift_place', (SELECT gp.number FROM public.reservation gr JOIN public.place gp ON gp.id_business = gr.id_business AND gp.id = gr.id_place
                                WHERE gr.id_business = o.id_business AND gr.id = o.id_reservation_gift_receiver),
                'printers', COALESCE((SELECT pg_catalog.jsonb_agg(mp.printer_name ORDER BY mp.printer_name) FROM public.menu_printer mp
                                       WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu), '[]'::jsonb)) ORDER BY o.id)
                FROM public.reservation_order o
                JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
                LEFT JOIN public.staff st ON st.id_business = o.id_business AND st.id = o.id_staff
               WHERE o.id_business = p_id_business AND o.id_reservation = r.id AND NOT o.is_printed AND o.parent_order_id IS NULL))
    ORDER BY b.first_at, r.id), '[]'::jsonb)
    FROM bills b
    JOIN public.reservation r ON r.id_business = p_id_business AND r.id = b.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
$$;
ALTER FUNCTION public.fn_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_print_jobs(bigint) FROM PUBLIC;

CREATE FUNCTION public.list_print_jobs(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$ SELECT public.fn_print_jobs(p_id_business) $$;
ALTER FUNCTION public.list_print_jobs(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_print_jobs(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_print_jobs(bigint) TO fasolya_local_server;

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
    SELECT o.id_reservation, pg_catalog.min(o.created_at) AS since
      FROM public.reservation_order o
     WHERE o.id_business = l.o_id_business AND NOT o.is_printed AND NOT o.is_deleted AND o.parent_order_id IS NULL
       AND o.created_at < pg_catalog.now() - interval '1 minute'
       AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = o.id_business AND mp.id_menu = o.id_menu)
     GROUP BY o.id_reservation
  )
  SELECT pg_catalog.jsonb_build_object('total', (SELECT pg_catalog.count(*) FROM late),
    'bills', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', x.id_reservation, 'place', x.number,
      'order_type', x.order_type, 'since', x.since) ORDER BY x.since)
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

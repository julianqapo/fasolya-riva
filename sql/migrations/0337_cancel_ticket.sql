-- 0337_cancel_ticket
--
-- RUNS ON: both
-- WHAT:    CANCEL TICKET RULE (owner, 2026-12-14): a dish cancelled after its ticket printed prints a "cancelled" ticket on its
--          section's printers, while the business's one switch on the Printers page is on (on by default).
--          printer.print_cancelled (default true) holds the switch on every printer; reservation_order.is_cancel_printed
--          (default true) is false while a "cancelled" ticket waits, with CHECK (is_cancel_printed OR is_deleted) NOT VALID;
--          trg_reservation_order_cancel_ticket sets it false when a printed line is cancelled on an open bill;
--          fn_print_jobs lists those lines (cancel_ticket); mark_lines_printed and fn_mark_closed_bills_printed set it true;
--          set_print_cancelled is the switch; list_printers says it; set_printer gives a new printer the business's choice.
-- WHY:     The kitchen cooks what its ticket says; a dish cancelled after the ticket printed was cooked and wasted. Example:
--          table 5 cancels the grill a minute after Send; the kitchen printer prints "Cancelled: 1 × Grill" and the cook stops.
-- SAFE:    Two columns with defaults: every row already saved waits for nothing, so no old cancellation ever prints; the
--          CHECK is NOT VALID (SAFE CONSTRAINT RULE) and every existing row passes it. A shop PC one version back sends no
--          is_cancel_printed in its sync rows: the cloud's default (true) applies. Function inputs unchanged; one new function.
-- MATCHES: sql/tables/printer.sql, sql/tables/reservation_order.sql, sql/triggers/fn_reservation_order_cancel_ticket.sql,
--          sql/rpc/{fn_print_jobs,mark_lines_printed,fn_mark_closed_bills_printed,set_print_cancelled,list_printers,set_printer}.sql
-- TESTS:   sql_test/attack/101_cancel_ticket.sql

ALTER TABLE public.printer ADD COLUMN print_cancelled boolean NOT NULL DEFAULT true;
ALTER TABLE public.reservation_order ADD COLUMN is_cancel_printed boolean NOT NULL DEFAULT true;
ALTER TABLE public.reservation_order ADD CONSTRAINT reservation_order_cancel_ticket_check CHECK (is_cancel_printed OR is_deleted) NOT VALID;
-- logins read every reservation_order column but price_buy (COST READ RULE, 0104): the new one too
GRANT SELECT (is_cancel_printed) ON public.reservation_order TO authenticated;

-- triggers/fn_reservation_order_cancel_ticket.sql
CREATE FUNCTION public.fn_reservation_order_cancel_ticket()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.is_printed AND NEW.parent_order_id IS NULL
     AND NOT (SELECT r.is_discharged FROM public.reservation r WHERE r.id_business = NEW.id_business AND r.id = NEW.id_reservation)
     AND EXISTS (SELECT 1 FROM public.menu_printer mp JOIN public.printer p ON p.id_business = mp.id_business AND p.id = mp.id_printer
                  WHERE mp.id_business = NEW.id_business AND mp.id_menu = NEW.id_menu AND p.print_cancelled) THEN
    NEW.is_cancel_printed := false;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_cancel_ticket() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_cancel_ticket() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_cancel_ticket BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
                     AND (OLD.is_deleted = false AND NEW.is_deleted = true))
  EXECUTE FUNCTION public.fn_reservation_order_cancel_ticket();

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
                                              'paper_mm', pr.paper_mm) ORDER BY pr.id)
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

-- rpc/mark_lines_printed.sql
CREATE OR REPLACE FUNCTION public.mark_lines_printed(p_id_business bigint, p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- a line's ticket, or the "cancelled" ticket of a line cancelled after it printed (CANCEL TICKET RULE, 0337)
  UPDATE public.reservation_order SET is_printed = true, is_cancel_printed = true, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = ANY (COALESCE(p_ids, '{}')) AND (NOT is_printed OR NOT is_cancel_printed);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_lines_printed(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_lines_printed(bigint, bigint[]) FROM PUBLIC;

-- rpc/fn_mark_closed_bills_printed.sql
CREATE OR REPLACE FUNCTION public.fn_mark_closed_bills_printed(p_id_business bigint)
RETURNS integer
LANGUAGE sql
SET search_path = ''
AS $$
  UPDATE public.reservation r
     SET bill_print_at = CASE WHEN r.bill_print_at < c.at THEN NULL ELSE r.bill_print_at END,
         receipt_print_at = CASE WHEN r.receipt_print_at < c.at THEN NULL ELSE r.receipt_print_at END
    FROM (SELECT (pg_catalog.date_trunc('day', (pg_catalog.now() AT TIME ZONE b.timezone) - interval '7 hours') + interval '7 hours')
                   AT TIME ZONE b.timezone AS at
            FROM public.business b WHERE b.id = p_id_business) c
   WHERE r.id_business = p_id_business AND (r.bill_print_at < c.at OR r.receipt_print_at < c.at);
  WITH cut AS (
    -- the latest 7:00 that has passed, in the business's time zone
    SELECT (pg_catalog.date_trunc('day', (pg_catalog.now() AT TIME ZONE b.timezone) - interval '7 hours') + interval '7 hours')
             AT TIME ZONE b.timezone AS at
      FROM public.business b WHERE b.id = p_id_business
  ), done AS (
    -- a "cancelled" ticket still waiting is dropped with them (CANCEL TICKET RULE, 0337): the bill was paid long ago
    UPDATE public.reservation_order o SET is_printed = true, is_cancel_printed = true, updated_at = pg_catalog.now()
      FROM public.reservation r, cut
     WHERE o.id_business = p_id_business AND (NOT o.is_printed OR NOT o.is_cancel_printed)
       AND r.id_business = o.id_business AND r.id = o.id_reservation AND r.is_discharged AND r.discharged_at < cut.at
    RETURNING o.id
  )
  SELECT pg_catalog.count(*)::integer FROM done
$$;
ALTER FUNCTION public.fn_mark_closed_bills_printed(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mark_closed_bills_printed(bigint) FROM PUBLIC;

-- rpc/list_printers.sql
CREATE OR REPLACE FUNCTION public.list_printers(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('name', 'sections') OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (   -- one row per printer, with the sections still in use that it prints (none yet: an empty list)
    SELECT p.id, p.hardware_id, p.name, p.paper_mm, p.prints_bills,
           COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', mp.id, 'id_menu', mp.id_menu, 'name', m.name) ORDER BY m.id)
             FILTER (WHERE m.id IS NOT NULL), '[]'::jsonb) AS sections,
           pg_catalog.count(m.id) AS n_sections
      FROM public.printer p
      LEFT JOIN public.menu_printer mp ON mp.id_business = p.id_business AND mp.id_printer = p.id
      LEFT JOIN public.menu m ON m.id_business = mp.id_business AND m.id = mp.id_menu AND NOT m.is_deleted
     WHERE p.id_business = l.o_id_business
     GROUP BY p.id_business, p.id
  ), ranked AS (   -- the chosen column, then the name, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'sections' THEN n_sections END ASC,
             CASE WHEN p_descending AND p_sort = 'sections' THEN n_sections END DESC,
             CASE WHEN p_descending AND p_sort = 'name' THEN pg_catalog.lower(name) END DESC,
             pg_catalog.lower(name)) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'hardware_id', hardware_id, 'name', name,
                'paper_mm', paper_mm, 'prints_bills', prints_bills, 'sections', sections) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    -- the business's one "Print cancelled dishes" switch (CANCEL TICKET RULE, 0337): on unless a printer has it off; no printer yet: on
    'print_cancelled', COALESCE((SELECT pg_catalog.bool_and(p.print_cancelled) FROM public.printer p WHERE p.id_business = l.o_id_business), true),
    'unprinted', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', m.id, 'name', m.name) ORDER BY m.id)
              FROM public.menu m WHERE m.id_business = l.o_id_business AND NOT m.is_deleted
               AND NOT EXISTS (SELECT 1 FROM public.menu_printer p WHERE p.id_business = m.id_business AND p.id_menu = m.id)), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_printers(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_printers(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_printers(text, boolean, integer) TO authenticated;

-- rpc/set_printer.sql
CREATE OR REPLACE FUNCTION public.set_printer(p_hardware_id text, p_name text, p_paper_mm integer, p_prints_bills boolean DEFAULT NULL)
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

-- rpc/set_print_cancelled.sql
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

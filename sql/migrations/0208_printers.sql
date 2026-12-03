-- 0208_printers
--
-- RUNS ON: both
-- WHAT:    (1) printer: the business's receipt printers, each with its name, its paper (80 or 58 mm) and the number it keeps
--          from the factory. (2) menu_printer points to a printer (id_printer) instead of holding its address; printer_name
--          stays in the table, empty. (3) set_printer and remove_printer; set_menu_printer takes the printer's row;
--          list_printers and fn_print_jobs answer the printers with name, paper and number (PRINTER RULE).
-- WHY:     Owner, 2026-12-03: everything about the printers is kept in the cloud, so a new PC only needs the owner's login;
--          each printer has its own paper size; staff know a printer by its name, never by its address, and nothing is set on
--          the router. Example: after a power cut the router gives the kitchen's printer another address; the tickets went
--          nowhere until someone found the new address and set every section again.
-- SAFE:    The old rows hold an address, which says nothing about which printer it is, so they are removed and staff give the
--          sections again. The foreign key and the CHECK are added NOT VALID. Done in one update, not two (SAFE CONSTRAINT
--          RULE), and set_menu_printer's input changes, because no shop runs yet and no release exists.
-- MATCHES: sql/tables/printer.sql, sql/tables/menu_printer.sql, sql/rpc/set_printer.sql, sql/rpc/remove_printer.sql,
--          sql/rpc/set_menu_printer.sql, sql/rpc/list_printers.sql, sql/rpc/fn_print_jobs.sql, sql/triggers/fn_mirror_guard.sql,
--          sql/triggers/fn_block_on_lockdown.sql; sql/RULES.md PRINTER RULE, SOFT-DELETE RULE. The sync trigger is 0209 (local).

-- tables/printer.sql
CREATE TABLE public.printer (
  id           bigserial    NOT NULL,
  id_business  bigint       NOT NULL,
  hardware_id  varchar(100) NOT NULL,
  name         varchar(60)  NOT NULL,
  paper_mm     smallint     NOT NULL DEFAULT 80,
  CONSTRAINT printer_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT printer_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT printer_hardware_key UNIQUE (id_business, hardware_id),
  CONSTRAINT printer_hardware_check CHECK (hardware_id ~ '^(net|usb):[A-Za-z0-9._:-]+$'),
  CONSTRAINT printer_name_check CHECK (name = pg_catalog.btrim(name) AND name <> ''),
  CONSTRAINT printer_paper_check CHECK (paper_mm IN (58, 80))
);
CREATE UNIQUE INDEX printer_name_key ON public.printer (id_business, pg_catalog.lower(name));

-- no login reads it directly (list_printers answers it): row security on, no policy
ALTER TABLE public.printer ENABLE ROW LEVEL SECURITY;
GRANT DELETE ON public.printer TO fasolya_api, fasolya_sync_apply;

CREATE TRIGGER trg_printer_mirror_guard BEFORE INSERT OR UPDATE OR DELETE ON public.printer
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_mirror_guard();
CREATE TRIGGER trg_printer_block_on_lockdown BEFORE INSERT OR UPDATE OR DELETE ON public.printer
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) EXECUTE FUNCTION public.fn_block_on_lockdown();

-- tables/menu_printer.sql
ALTER TABLE public.menu_printer DISABLE TRIGGER USER;
DELETE FROM public.menu_printer;
ALTER TABLE public.menu_printer ENABLE TRIGGER USER;
ALTER TABLE public.menu_printer ALTER COLUMN printer_name DROP NOT NULL;
ALTER TABLE public.menu_printer ADD COLUMN id_printer bigint NULL;
ALTER TABLE public.menu_printer ADD CONSTRAINT menu_printer_printer_key UNIQUE (id_business, id_menu, id_printer);
ALTER TABLE public.menu_printer ADD CONSTRAINT menu_printer_printer_check CHECK (id_printer IS NOT NULL) NOT VALID;
ALTER TABLE public.menu_printer ADD CONSTRAINT menu_printer_printer_fkey FOREIGN KEY (id_business, id_printer)
  REFERENCES public.printer (id_business, id) ON DELETE RESTRICT NOT VALID;

-- rpc/set_printer.sql
CREATE FUNCTION public.set_printer(p_hardware_id text, p_name text, p_paper_mm integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text := pg_catalog.btrim(COALESCE(p_name, '')); v_old public.printer; v_id bigint; v_changes jsonb := '{}'::jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  IF COALESCE(p_hardware_id, '') !~ '^(net|usb):[A-Za-z0-9._:-]+$' OR pg_catalog.char_length(p_hardware_id) > 100
     OR pg_catalog.char_length(v_name) NOT BETWEEN 1 AND 60 OR p_paper_mm IS NULL OR p_paper_mm NOT IN (58, 80) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a printer the shop PC found, a name of 1 to 60 characters, and 58 or 80 mm paper', 'printer', NULL);
  END IF;
  SELECT * INTO v_old FROM public.printer WHERE id_business = l.o_id_business AND hardware_id = p_hardware_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.printer WHERE id_business = l.o_id_business AND hardware_id <> p_hardware_id
              AND pg_catalog.lower(name) = pg_catalog.lower(v_name)) THEN
    PERFORM public.fn_raise('PRINTER_NAME_TAKEN', pg_catalog.format('another printer is already called %s', v_name), 'printer', v_old.id);
  END IF;
  IF v_old.id IS NULL THEN
    INSERT INTO public.printer (id_business, hardware_id, name, paper_mm) VALUES (l.o_id_business, p_hardware_id, v_name, p_paper_mm) RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'insert', pg_catalog.jsonb_build_object('name', v_name, 'paper_mm', p_paper_mm), l.o_id_staff, NULL);
  ELSE
    v_id := v_old.id;
    IF v_old.name <> v_name THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('name', pg_catalog.jsonb_build_object('old_value', v_old.name, 'new_value', v_name));
    END IF;
    IF v_old.paper_mm <> p_paper_mm THEN
      v_changes := v_changes || pg_catalog.jsonb_build_object('paper_mm', pg_catalog.jsonb_build_object('old_value', v_old.paper_mm, 'new_value', p_paper_mm));
    END IF;
    IF v_changes <> '{}'::jsonb THEN   -- "Try again" after a lost answer changes nothing and logs nothing
      UPDATE public.printer SET name = v_name, paper_mm = p_paper_mm WHERE id_business = l.o_id_business AND id = v_id;
      PERFORM public.fn_log(l.o_id_business, 'printer', v_id, 'update', v_changes, l.o_id_staff, NULL);
    END IF;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_printer(text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_printer(text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_printer(text, text, integer) TO authenticated;

-- rpc/remove_printer.sql
CREATE FUNCTION public.remove_printer(p_id_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  SELECT name INTO v_name FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer FOR UPDATE;
  IF v_name IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'printer not found', 'printer', p_id_printer); END IF;
  DELETE FROM public.menu_printer WHERE id_business = l.o_id_business AND id_printer = p_id_printer;
  DELETE FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer;
  PERFORM public.fn_log(l.o_id_business, 'printer', p_id_printer, 'delete', pg_catalog.jsonb_build_object('name', v_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_printer);
END
$$;
ALTER FUNCTION public.remove_printer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_printer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_printer(bigint) TO authenticated;

-- rpc/set_menu_printer.sql
DROP FUNCTION public.set_menu_printer(bigint, text);
CREATE FUNCTION public.set_menu_printer(p_id_menu bigint, p_id_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_name text; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  SELECT name INTO v_name FROM public.printer WHERE id_business = l.o_id_business AND id = p_id_printer FOR SHARE;
  IF v_name IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('printer %s not found', p_id_printer), 'printer', p_id_printer); END IF;
  INSERT INTO public.menu_printer (id_business, id_menu, id_printer) VALUES (l.o_id_business, p_id_menu, p_id_printer)
  ON CONFLICT (id_business, id_menu, id_printer) DO NOTHING RETURNING id INTO v_id;
  IF v_id IS NULL THEN   -- already set (another tablet, or a "Try again"): nothing to change or log
    SELECT id INTO v_id FROM public.menu_printer WHERE id_business = l.o_id_business AND id_menu = p_id_menu AND id_printer = p_id_printer;
  ELSE
    PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'insert', pg_catalog.jsonb_build_object('id_menu', p_id_menu, 'printer', v_name), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_menu_printer(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_menu_printer(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_menu_printer(bigint, bigint) TO authenticated;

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
    SELECT p.id, p.hardware_id, p.name, p.paper_mm,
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
                'paper_mm', paper_mm, 'sections', sections) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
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
     GROUP BY o.id_reservation ORDER BY 2 LIMIT 20
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation', r.id, 'place', pl.number, 'order_type', r.order_type,
    'lines', (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'product', p.name, 'quantity', o.quantity, 'note', o.note,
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

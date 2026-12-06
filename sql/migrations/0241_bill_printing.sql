-- 0241_bill_printing
--
-- RUNS ON: both
-- WHAT:    BILL PRINT RULE (owner, 2026-12-06): staff choose one printer for bills (printer.prints_bills, one per business);
--          it prints the bill when someone asks for it (the waiter or the customer's app) and the receipt when the bill
--          closes: the dishes, the total, the discount, the payments by method and currency, the change, what was forgiven,
--          the debt with the customer's name, the tips. "Print" on the Bill page prints either again.
--          - reservation.bill_print_at / receipt_print_at: what waits for the bills printer, set by trg_reservation_print_wait
--            (fn_reservation_print_wait) and print_bill_again, cleared by the shop PC after printing (mark_bill_printed,
--            mark_bill_printed_cloud), by set_printer / remove_printer when no printer prints bills any more, and by the
--            7 am step (fn_mark_closed_bills_printed) for what waited since before 7:00.
--          - fn_bill_prints, list_bill_prints (the shop PC's role), list_bill_prints_cloud: what to print.
--          - set_printer takes p_prints_bills (DEFAULT NULL: as it is); list_printers answers prints_bills;
--            list_print_problems also answers a bill or receipt not printed after a minute ("what").
-- WHY:     The customer sees on paper how much to pay, and keeps on paper what they paid and how. Example: table 4 asks for the
--          bill in the app; the counter's printer prints "Table 4: 45,000 IQD"; they pay 20,000 cash and $20, and the receipt
--          shows both, the change and what is left.
-- SAFE:    New columns are nullable or have a DEFAULT; the CHECKs are NOT VALID (SAFE CONSTRAINT RULE) and no row can break
--          them (the columns are new). set_printer's new input has a DEFAULT, so a version one back still calls it.
-- MATCHES: sql/tables/printer.sql, sql/tables/reservation.sql, sql/triggers/fn_reservation_print_wait.sql,
--          sql/rpc/fn_bill_prints.sql, list_bill_prints.sql, list_bill_prints_cloud.sql, mark_bill_printed.sql,
--          mark_bill_printed_cloud.sql, print_bill_again.sql, set_printer.sql, remove_printer.sql, list_printers.sql,
--          list_print_problems.sql, fn_mark_closed_bills_printed.sql

-- tables/printer.sql
ALTER TABLE public.printer ADD COLUMN prints_bills boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX printer_bills_key ON public.printer (id_business) WHERE prints_bills;

-- tables/reservation.sql
ALTER TABLE public.reservation ADD COLUMN bill_print_at timestamptz NULL, ADD COLUMN receipt_print_at timestamptz NULL;
ALTER TABLE public.reservation ADD CONSTRAINT reservation_bill_print_check CHECK (bill_print_at IS NULL OR NOT is_discharged) NOT VALID;
ALTER TABLE public.reservation ADD CONSTRAINT reservation_receipt_print_check CHECK (receipt_print_at IS NULL OR is_discharged) NOT VALID;
CREATE INDEX reservation_print_wait_idx ON public.reservation (id_business)
  WHERE bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL;

-- triggers/fn_reservation_print_wait.sql
CREATE FUNCTION public.fn_reservation_print_wait()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closing boolean := NEW.is_discharged AND NOT OLD.is_discharged;
        v_asked boolean := NOT NEW.is_discharged AND OLD.bill_requested_at IS NULL AND NEW.bill_requested_at IS NOT NULL;
        v_unasked boolean := NOT NEW.is_discharged AND OLD.bill_requested_at IS NOT NULL AND NEW.bill_requested_at IS NULL;
BEGIN
  IF NOT (v_closing OR v_asked OR v_unasked) THEN RETURN NEW; END IF;
  -- "not local" means cloud (fn_mirror_guard): the cloud copy of a hybrid business is the shop PC's to decide
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND EXISTS (SELECT 1 FROM public.business WHERE id = NEW.id_business AND sync_type = 'hybrid') THEN
    RETURN NEW;
  END IF;
  IF v_unasked THEN
    NEW.bill_print_at := NULL;
  ELSIF v_closing THEN
    NEW.bill_print_at := NULL;
    IF NEW.total > 0 AND EXISTS (SELECT 1 FROM public.printer WHERE id_business = NEW.id_business AND prints_bills) THEN
      NEW.receipt_print_at := pg_catalog.now();
    END IF;
  ELSIF NEW.total > 0 AND EXISTS (SELECT 1 FROM public.printer WHERE id_business = NEW.id_business AND prints_bills) THEN
    NEW.bill_print_at := COALESCE(NEW.bill_print_at, pg_catalog.now());
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_print_wait() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_print_wait() FROM PUBLIC;
CREATE TRIGGER trg_reservation_print_wait BEFORE UPDATE ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_print_wait();

-- rpc/fn_bill_prints.sql
CREATE FUNCTION public.fn_bill_prints(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH pr AS (
    SELECT hardware_id, name, paper_mm FROM public.printer WHERE id_business = p_id_business AND prints_bills
  ), waiting AS (
    SELECT r.*, CASE WHEN r.receipt_print_at IS NOT NULL THEN 'receipt' ELSE 'bill' END AS kind,
           COALESCE(r.receipt_print_at, r.bill_print_at) AS since
      FROM public.reservation r
     WHERE r.id_business = p_id_business AND (r.bill_print_at IS NOT NULL OR r.receipt_print_at IS NOT NULL)
       AND EXISTS (SELECT 1 FROM pr)
     ORDER BY COALESCE(r.receipt_print_at, r.bill_print_at), r.id
     LIMIT 20
  )
  SELECT pg_catalog.jsonb_build_object(
    'printer', (SELECT pg_catalog.to_jsonb(pr) FROM pr),
    'bills', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_reservation', w.id, 'kind', w.kind, 'since', w.since, 'order_type', w.order_type,
      'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = w.id_business AND pl.id = w.id_place),
      'business', (SELECT b.name FROM public.business b WHERE b.id = w.id_business),
      'opened_at', w.created_at, 'closed_at', w.discharged_at,
      'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                     FROM public.currency c WHERE c.id_business = w.id_business AND c.is_base),
      'total', w.total, 'final_total', w.final_total, 'paid', w.paid,
      -- one line per dish and price; "amount" adds each row's own rounding, so the lines add up to the total exactly
      'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell,
                  'amount', x.amount) ORDER BY x.first)
                FROM (SELECT o.id_product, o.price_sell, pg_catalog.sum(o.quantity) AS q, pg_catalog.sum(pg_catalog.round(o.quantity * o.price_sell)) AS amount,
                             pg_catalog.min(o.id) AS first
                        FROM public.reservation_order o
                       WHERE o.id_business = w.id_business AND o.id_reservation = w.id AND NOT o.is_deleted
                       GROUP BY o.id_product, o.price_sell) x
                JOIN public.product p ON p.id_business = w.id_business AND p.id = x.id_product), '[]'::jsonb),
      -- a cancelled row and the row that cancels it share type, method, currency and customer, so they add up to 0
      'money', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('type', m.type, 'method', m.payment_method, 'change', m.is_change,
                  'amount', m.amount,
                  'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol, 'decimal_places', c.decimal_places)
                                 FROM public.currency c WHERE c.id_business = w.id_business AND c.id = m.id_currency),
                  'customer', (SELECT bc.name FROM public.business_customer bc WHERE bc.id_business = w.id_business AND bc.id = m.id_business_customer))
                  ORDER BY m.first)
                FROM (SELECT t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer,
                             pg_catalog.sum(t.amount) AS amount, pg_catalog.min(t.id) AS first
                        FROM public.reservation_transaction t
                       WHERE t.id_business = w.id_business AND t.id_reservation = w.id
                       GROUP BY t.type, t.payment_method, t.is_change, t.id_currency, t.id_business_customer
                      HAVING pg_catalog.sum(t.amount) <> 0) m), '[]'::jsonb)
    ) ORDER BY w.since, w.id) FROM waiting w), '[]'::jsonb))
$$;
ALTER FUNCTION public.fn_bill_prints(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_prints(bigint) FROM PUBLIC;

-- rpc/list_bill_prints.sql
CREATE FUNCTION public.list_bill_prints(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$ SELECT public.fn_bill_prints(p_id_business) $$;
ALTER FUNCTION public.list_bill_prints(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_prints(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_prints(bigint) TO fasolya_local_server;

-- rpc/list_bill_prints_cloud.sql
CREATE FUNCTION public.list_bill_prints_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.fn_bill_prints(public.fn_server_login());
END
$$;
ALTER FUNCTION public.list_bill_prints_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_prints_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_prints_cloud() TO authenticated;

-- rpc/mark_bill_printed.sql
CREATE FUNCTION public.mark_bill_printed(p_id_business bigint, p_id_reservation bigint, p_since timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  UPDATE public.reservation
     SET bill_print_at = CASE WHEN bill_print_at = p_since THEN NULL ELSE bill_print_at END,
         receipt_print_at = CASE WHEN receipt_print_at = p_since THEN NULL ELSE receipt_print_at END
   WHERE id_business = p_id_business AND id = p_id_reservation AND (bill_print_at = p_since OR receipt_print_at = p_since);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_printed(bigint, bigint, timestamptz) TO fasolya_local_server;

-- rpc/mark_bill_printed_cloud.sql
CREATE FUNCTION public.mark_bill_printed_cloud(p_id_reservation bigint, p_since timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.mark_bill_printed(public.fn_server_login(), p_id_reservation, p_since);
END
$$;
ALTER FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_printed_cloud(bigint, timestamptz) TO authenticated;

-- rpc/print_bill_again.sql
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

-- set_printer: a new input, so the old one is dropped first (CREATE OR REPLACE would add a second set_printer beside it)
DROP FUNCTION public.set_printer(text, text, integer);

-- rpc/set_printer.sql
CREATE FUNCTION public.set_printer(p_hardware_id text, p_name text, p_paper_mm integer, p_prints_bills boolean DEFAULT NULL)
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
    INSERT INTO public.printer (id_business, hardware_id, name, paper_mm, prints_bills) VALUES (l.o_id_business, p_hardware_id, v_name, p_paper_mm, v_bills) RETURNING id INTO v_id;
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

-- rpc/remove_printer.sql
CREATE OR REPLACE FUNCTION public.remove_printer(p_id_printer bigint)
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

-- rpc/list_print_problems.sql
CREATE OR REPLACE FUNCTION public.list_print_problems()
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
    UPDATE public.reservation_order o SET is_printed = true, updated_at = pg_catalog.now()
      FROM public.reservation r, cut
     WHERE o.id_business = p_id_business AND NOT o.is_printed
       AND r.id_business = o.id_business AND r.id = o.id_reservation AND r.is_discharged AND r.discharged_at < cut.at
    RETURNING o.id
  )
  SELECT pg_catalog.count(*)::integer FROM done
$$;
ALTER FUNCTION public.fn_mark_closed_bills_printed(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mark_closed_bills_printed(bigint) FROM PUBLIC;

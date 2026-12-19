-- 0372_batch_source_removed
--
-- RUNS ON: both
-- WHAT:    Removes product_finish.source, its CHECK and its type (batch_source), and receive_stock's p_source input.
--          Whether a batch was bought is whether it has its invoice (product_finish.id_invoice); every function and
--          trigger that read source reads id_invoice now: the batch guard (a new batch without an invoice:
--          BATCH_NEEDS_INVOICE), the cost in base (an invoice's rate, else already base), the lock on a saved batch's
--          fixed fields, a return to the supplier (only a batch with an invoice), the two insights, and a paper's lines.
-- WHY:     Owner, 2026-12-19: since 0371 every new batch comes on an invoice, and the table's CHECK already tied
--          source = 'purchase' to id_invoice being set, so source said nothing id_invoice did not. Example:
--          product_finish.source 'purchase' with id_invoice 5, or 'production' with id_invoice NULL. This is the owner's
--          exception, by name, to "schema changes are additive only" (CLAUDE.md section 2, Database rules, rule 1), with
--          receive_stock.p_source in scripts/release/inputs-removed.json.
-- SAFE:    A batch made in-house before 0371 keeps id_invoice NULL, so it still costs in base and still cannot go back to
--          a supplier. The sync fills a row from the table's own columns (jsonb_populate_record), so a row that still
--          carries source is taken without it. Old Log rows keep their 'source' detail; the change history still has
--          its words (shared/ui/log-words.ts). The trigger whose WHEN read source is made again first, so the column
--          can go.
-- MATCHES: sql/tables/product_finish.sql; sql/rpc/receive_stock.sql, fn_receive_lines.sql, fn_record_movement.sql,
--          insight_suppliers.sql, insight_shopping_list.sql; sql/triggers/fn_product_finish_not_prepared.sql,
--          fn_product_finish_set_cost_base.sql, fn_product_finish_lock_fields.sql; sql/RULES.md (STOCK FROM AN INVOICE
--          RULE, PRODUCT_FINISH — SOURCE)
-- TESTS:   sql_test/attack/06_stock.sql (H04, H15), sql_test/attack/22_database_gate.sql (T08), sql_test/20_stock_flow.sql


-- triggers/fn_product_finish_not_prepared.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_not_prepared()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_prepared) THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', pg_catalog.format('product %s is cooked to order and has no stock', NEW.id_product), 'product', NEW.id_product);
  END IF;
  -- STOCK FROM AN INVOICE RULE (0371): batches saved without an invoice before 0371 stay; no new one is made
  IF NEW.id_invoice IS NULL THEN
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', pg_catalog.format('stock for product %s comes in only on a supplier''s invoice', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_not_prepared() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_not_prepared() FROM PUBLIC;

-- triggers/fn_product_finish_set_cost_base.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_set_cost_base()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_rate numeric; v_base numeric;
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR KEY SHARE;
  -- NUMBER LIMIT RULE (0144): the total and the cost of one are checked before they are saved, so a huge total over a tiny
  -- quantity is refused with its own code, never "numeric field overflow"; the total is a number with 3 digits after the
  -- point (MONEY IS A NUMBER RULE, 0244), the cost of one with 6 (UNIT COST RULE, 0349)
  IF NEW.total_cost IS NULL THEN PERFORM public.fn_check_amount(pg_catalog.round(NEW.quantity * NEW.cost, 3), 'product_finish', NEW.id); END IF;
  NEW.total_cost := COALESCE(NEW.total_cost, pg_catalog.round(NEW.quantity * NEW.cost, 3));
  PERFORM public.fn_check_amount(NEW.total_cost, 'product_finish', NEW.id);
  PERFORM public.fn_check_amount(pg_catalog.round(NEW.total_cost / NEW.quantity, 3), 'product_finish', NEW.id);
  NEW.cost := pg_catalog.round(NEW.total_cost / NEW.quantity, 6);
  IF NEW.id_invoice IS NOT NULL THEN
    SELECT i.exchange_rate INTO v_rate
      FROM public.invoice i
     WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', NEW.id_invoice), 'invoice', NEW.id_invoice);
    END IF;
    -- MONEY MATH RULE: one rounding, from the exact total (not from the rounded cost of one)
    v_base := pg_catalog.round(NEW.total_cost * v_rate / NEW.quantity, 6);
    PERFORM public.fn_check_amount(pg_catalog.round(v_base, 3), 'product_finish', NEW.id);
    NEW.cost_base := v_base;
  ELSE
    NEW.cost_base := NEW.cost;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_set_cost_base() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_set_cost_base() FROM PUBLIC;

-- triggers/fn_product_finish_lock_fields.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.id_product IS DISTINCT FROM OLD.id_product
     OR NEW.id_invoice IS DISTINCT FROM OLD.id_invoice
     OR COALESCE(pg_catalog.current_setting('app.correct_batch', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BATCH_LOCKED',
      pg_catalog.format('batch %s.%s: product and invoice cannot change; quantity and total only through correct_batch', NEW.id_business, NEW.id),
      'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_lock_fields() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_lock_fields() FROM PUBLIC;

-- rpc/fn_record_movement.sql
CREATE OR REPLACE FUNCTION public.fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
  p_quantity numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_prod bigint; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, p_function,
    pg_catalog.jsonb_build_object('b', p_id_product_finish, 'q', p_quantity));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product_finish', p_id_product_finish);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product_finish', p_id_product_finish);   -- NUMBER LIMIT RULE (0144)
  IF p_type = 'returned_to_supplier' AND b.id_invoice IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'only a purchased batch can go back to its supplier', 'product_finish', p_id_product_finish);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, note)
  VALUES (l.o_id_business, p_id_product_finish, p_type, p_quantity, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', p_type, 'id_product_finish', p_id_product_finish, 'quantity', p_quantity), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) FROM PUBLIC;

-- rpc/insight_suppliers.sql
CREATE OR REPLACE FUNCTION public.insight_suppliers(p_filter text, p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'cheaper', 'raised') OR p_sort IS NULL
     OR p_sort NOT IN ('name', 'last', 'cheapest', 'saving', 'saving_month', 'rise') OR p_descending IS NULL
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter, sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH buys AS (   -- every batch bought on an invoice in the last 365 days, newest first per product and supplier
    SELECT f.id, f.id_product, i.id_supplier, f.cost_base AS price, f.quantity, f.created_at AS at,
           pg_catalog.row_number() OVER (PARTITION BY f.id_product, i.id_supplier ORDER BY f.created_at DESC, f.id DESC) AS k,
           pg_catalog.row_number() OVER (PARTITION BY f.id_product ORDER BY f.created_at DESC, f.id DESC) AS k_all
      FROM public.product_finish f
      JOIN public.invoice i ON i.id_business = f.id_business AND i.id = f.id_invoice
     WHERE f.id_business = l.o_id_business AND f.id_invoice IS NOT NULL AND f.created_at >= pg_catalog.now() - interval '365 days'
  ), offer AS (    -- each supplier's latest price, and the one before it from the same supplier
    SELECT b.id_product, b.id_supplier, s.name AS supplier, b.price, b.at, (s.is_active AND NOT s.is_deleted) AS in_use,
           (SELECT b2.price FROM buys b2 WHERE b2.id_product = b.id_product AND b2.id_supplier = b.id_supplier AND b2.k = 2) AS before
      FROM buys b JOIN public.supplier s ON s.id_business = l.o_id_business AND s.id = b.id_supplier
     WHERE b.k = 1
  ), per AS (
    SELECT p.id, p.name, p.unit,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', b.id_supplier, 'supplier', s.name, 'price', b.price, 'at', b.at)
              FROM buys b JOIN public.supplier s ON s.id_business = l.o_id_business AND s.id = b.id_supplier
             WHERE b.id_product = p.id AND b.k_all = 1) AS last,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'price', o.price, 'at', o.at)
              FROM offer o WHERE o.id_product = p.id AND o.in_use ORDER BY o.price, o.at DESC, o.id_supplier LIMIT 1) AS cheapest,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'before', o.before, 'price', o.price,
                     'percent', pg_catalog.round((o.price - o.before) / o.before, 4), 'at', o.at)
              FROM offer o WHERE o.id_product = p.id AND o.before > 0 AND o.price > o.before
             ORDER BY (o.price - o.before) / o.before DESC, o.at DESC, o.id_supplier LIMIT 1) AS rise,
           (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'price', o.price,
                     'at', o.at, 'in_use', o.in_use) ORDER BY o.price, o.at DESC, o.id_supplier)
              FROM offer o WHERE o.id_product = p.id) AS offers
      FROM public.product p
     WHERE p.id_business = l.o_id_business AND NOT p.is_deleted
       AND EXISTS (SELECT 1 FROM buys b WHERE b.id_product = p.id)
  ), shown_all AS (
    SELECT x.*,
           GREATEST(0, (x.last ->> 'price')::numeric - (x.cheapest ->> 'price')::numeric) AS saving,
           COALESCE((SELECT pg_catalog.sum(pg_catalog.round(b.quantity * GREATEST(0, b.price - (x.cheapest ->> 'price')::numeric), 3))
                       FROM buys b WHERE b.id_product = x.id AND b.at >= pg_catalog.now() - interval '30 days'), 0) AS saving_month,
           (x.rise ->> 'percent')::numeric AS rise_sort
      FROM per x
  ), shown AS (
    SELECT * FROM shown_all
     WHERE p_filter = 'all' OR (p_filter = 'cheaper' AND saving > 0) OR (p_filter = 'raised' AND rise IS NOT NULL)
  ), ranked AS (
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'last' THEN (s.last ->> 'price')::numeric
               WHEN 'cheapest' THEN (s.cheapest ->> 'price')::numeric WHEN 'saving' THEN s.saving
               WHEN 'saving_month' THEN s.saving_month WHEN 'rise' THEN s.rise_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'last' THEN (s.last ->> 'price')::numeric
               WHEN 'cheapest' THEN (s.cheapest ->> 'price')::numeric WHEN 'saving' THEN s.saving
               WHEN 'saving_month' THEN s.saving_month WHEN 'rise' THEN s.rise_sort END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit, 'last', last,
              'cheapest', cheapest, 'saving', saving, 'saving_month', saving_month, 'rise', rise, 'offers', offers) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM shown_all),
              'cheaper', (SELECT pg_catalog.count(*) FROM shown_all WHERE saving > 0),
              'raised', (SELECT pg_catalog.count(*) FROM shown_all WHERE rise IS NOT NULL)),
    'saving_month', (SELECT COALESCE(pg_catalog.sum(saving_month), 0) FROM shown_all))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_suppliers(text, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_suppliers(text, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_suppliers(text, text, boolean, text, integer) TO authenticated;

-- rpc/insight_shopping_list.sql
CREATE OR REPLACE FUNCTION public.insight_shopping_list(p_days integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_key text; v_page jsonb; v_need jsonb := '[]'; v_offset integer := 0; v_done boolean := false; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_days IS NULL OR p_days NOT IN (7, 30) THEN
    PERFORM public.fn_raise('INVALID_VALUE', '7 or 30 days', NULL, NULL);
  END IF;
  v_key := CASE p_days WHEN 7 THEN 'buy_week' ELSE 'buy_month' END;

  -- what to buy: the forecast's own numbers (one count, never a second one), largest first, read until nothing is to buy
  WHILE NOT v_done LOOP
    v_page := public.insight_forecast(v_key, true, 'en', v_offset);
    v_need := v_need || COALESCE((SELECT pg_catalog.jsonb_agg(r) FROM pg_catalog.jsonb_array_elements(v_page -> 'rows') r
                                   WHERE COALESCE((r ->> v_key)::numeric, 0) > 0), '[]'::jsonb);
    v_done := pg_catalog.jsonb_array_length(v_page -> 'rows') < 50
              OR COALESCE((v_page -> 'rows' -> 49 ->> v_key)::numeric, 0) <= 0;
    v_offset := v_offset + 50;
  END LOOP;

  WITH need AS (
    SELECT (r ->> 'id')::bigint AS id, r -> 'name' AS name, r ->> 'unit' AS unit, (r ->> v_key)::numeric AS quantity
      FROM pg_catalog.jsonb_array_elements(v_need) r
  ), buys AS (   -- each supplier's latest price for one unit, the last 365 days (as insight_suppliers)
    SELECT f.id_product, i.id_supplier, f.cost_base AS price, f.created_at,
           pg_catalog.row_number() OVER (PARTITION BY f.id_product, i.id_supplier ORDER BY f.created_at DESC, f.id DESC) AS k
      FROM public.product_finish f
      JOIN public.invoice i ON i.id_business = f.id_business AND i.id = f.id_invoice
     WHERE f.id_business = l.o_id_business AND f.id_invoice IS NOT NULL AND f.created_at >= pg_catalog.now() - interval '365 days'
       AND f.id_product IN (SELECT id FROM need)
  ), best AS (     -- the cheapest supplier still in use
    SELECT DISTINCT ON (b.id_product) b.id_product, b.id_supplier, s.name AS supplier, b.price
      FROM buys b JOIN public.supplier s ON s.id_business = l.o_id_business AND s.id = b.id_supplier
     WHERE b.k = 1 AND s.is_active AND NOT s.is_deleted
     ORDER BY b.id_product, b.price, b.created_at DESC, b.id_supplier
  ), lines AS (
    SELECT n.id, n.name, n.unit, b.id_supplier, b.supplier, b.price,
           CASE WHEN n.unit IN ('piece', 'portion', 'tray') THEN pg_catalog.ceil(n.quantity) ELSE n.quantity END AS quantity
      FROM need n LEFT JOIN best b ON b.id_product = n.id
  ), per AS (
    SELECT id_supplier, supplier, pg_catalog.sum(pg_catalog.round(quantity * price, 3)) AS total,
           pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit, 'quantity', quantity, 'price', price,
             'total', pg_catalog.round(quantity * price, 3))
             ORDER BY COALESCE(NULLIF(name ->> 'ar', ''), name ->> 'en'), id) AS lines
      FROM lines WHERE id_supplier IS NOT NULL GROUP BY id_supplier, supplier
  )
  SELECT pg_catalog.jsonb_build_object(
    'suppliers', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_supplier', id_supplier, 'supplier', supplier,
                   'total', total, 'lines', lines) ORDER BY total DESC, id_supplier) FROM per), '[]'::jsonb),
    'unassigned', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit,
                   'quantity', quantity) ORDER BY id) FROM lines WHERE id_supplier IS NULL), '[]'::jsonb),
    'total', (SELECT COALESCE(pg_catalog.sum(total), 0) FROM per),
    'days', p_days)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_shopping_list(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_shopping_list(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_shopping_list(integer) TO authenticated;

-- rpc/fn_receive_lines.sql
CREATE OR REPLACE FUNCTION public.fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE e jsonb; i integer; v_known bigint[] := '{}'; v_new boolean := false; v_bad boolean; v_d date; v_u public.product_unit;
  v_id bigint; v_ids bigint[] := '{}'; v_code text; v_had text; v_batch bigint; v_out jsonb := '[]'::jsonb;
BEGIN
  IF pg_catalog.jsonb_typeof(p_lines) IS DISTINCT FROM 'array' OR pg_catalog.jsonb_array_length(p_lines) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'one to 100 lines', 'invoice', p_id_invoice);
  END IF;

  -- 1. every line's shape, before anything is read or saved (REQUEST VALIDATION RULE)
  FOR e, i IN SELECT x.v, x.n FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY x(v, n) LOOP
    IF pg_catalog.jsonb_typeof(e) IS DISTINCT FROM 'object'
       OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(e) k
                   WHERE k NOT IN ('id_product', 'name', 'id_menu', 'unit', 'quantity', 'total', 'expiry', 'barcode'))
       OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number' OR pg_catalog.jsonb_typeof(e -> 'total') IS DISTINCT FROM 'number'
       OR COALESCE(pg_catalog.jsonb_typeof(e -> 'expiry'), 'null') NOT IN ('null', 'string')
       OR COALESCE(pg_catalog.jsonb_typeof(e -> 'barcode'), 'null') NOT IN ('null', 'string') THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: only a product, quantity, total, expiry and barcode', i), 'invoice', p_id_invoice);
    END IF;
    IF e ? 'id_product' THEN
      -- a known product: its id, and nothing of a new one
      IF e ? 'name' OR e ? 'id_menu' OR e ? 'unit' OR COALESCE(e ->> 'id_product', '') !~ '^[0-9]{1,18}$' THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: a known product or a new one, not both', i), 'invoice', p_id_invoice);
      END IF;
      v_known := v_known || (e ->> 'id_product')::bigint;
    ELSE
      -- a new product: its name, section and unit
      v_bad := COALESCE(e ->> 'id_menu', '') !~ '^[0-9]{1,18}$' OR pg_catalog.jsonb_typeof(e -> 'unit') IS DISTINCT FROM 'string';
      IF NOT v_bad THEN
        BEGIN v_u := (e ->> 'unit')::public.product_unit; EXCEPTION WHEN OTHERS THEN v_bad := true; END;
      END IF;
      IF v_bad THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: a new product needs its section and unit', i), 'invoice', p_id_invoice);
      END IF;
      -- UNIT RULE (owner, 2026-12-16, 0366): the unit is piece, kilo or litre; portion, tray, gram
      -- and millilitre cannot be made here either
      IF v_u IN ('portion', 'tray', 'g', 'ml') THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the unit is piece, kilo or litre', i), 'invoice', p_id_invoice);
      END IF;
      IF NOT public.fn_name_valid(e -> 'name') THEN   -- the four languages, each text of at most 120 characters (0193)
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the name is en, ar, syr and ku', i), 'invoice', p_id_invoice);
      END IF;
      IF NOT public.fn_name_filled(e -> 'name') THEN
        PERFORM public.fn_raise('NAME_REQUIRED', pg_catalog.format('line %s: write the new product''s name', i), 'invoice', p_id_invoice);
      END IF;
      v_new := true;
    END IF;
    IF e ->> 'expiry' IS NOT NULL THEN
      v_bad := e ->> 'expiry' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
      IF NOT v_bad THEN
        BEGIN v_d := (e ->> 'expiry')::date; EXCEPTION WHEN OTHERS THEN v_bad := true; END;
      END IF;
      IF v_bad THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the expiry is a day, YYYY-MM-DD', i), 'invoice', p_id_invoice);
      END IF;
    END IF;
    IF e ->> 'barcode' IS NOT NULL AND e ->> 'barcode' !~ '^[0-9A-Za-z._-]{3,64}$' THEN
      PERFORM public.fn_raise('BARCODE_INVALID', pg_catalog.format('line %s: a barcode is 3 to 64 letters or digits', i), 'invoice', p_id_invoice);
    END IF;
    -- a real number above 0, and a total of 0 or more (a jsonb number is never NaN)
    IF NOT ((e ->> 'quantity')::numeric > 0) OR (e ->> 'total')::numeric < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', pg_catalog.format('line %s: quantity more than 0 and the total 0 or more', i), 'invoice', p_id_invoice);
    END IF;
    PERFORM public.fn_check_quantity((e ->> 'quantity')::numeric, 'invoice', p_id_invoice);   -- NUMBER LIMIT RULE (0144)
    PERFORM public.fn_check_amount((e ->> 'total')::numeric, 'invoice', p_id_invoice);
  END LOOP;
  IF v_new AND NOT public.fn_has_permission(p_id_business, p_id_staff, 'manage_menu') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'adding a new product needs the menu permission', 'staff', p_id_staff);
  END IF;

  -- 2. the known products, locked in id order before anything else (LOCK BEFORE READ)
  FOR v_id IN SELECT DISTINCT u FROM pg_catalog.unnest(v_known) u ORDER BY u LOOP
    PERFORM 1 FROM public.product WHERE id_business = p_id_business AND id = v_id AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', v_id), 'product', v_id); END IF;
    PERFORM 1 FROM public.product WHERE id_business = p_id_business AND id = v_id AND is_prepared;
    IF FOUND THEN PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', v_id); END IF;
  END LOOP;

  -- 3. each line's product: the new ones made, the barcodes given
  FOR e IN SELECT x.v FROM pg_catalog.jsonb_array_elements(p_lines) x(v) LOOP
    IF e ? 'id_product' THEN
      v_id := (e ->> 'id_product')::bigint;
    ELSE
      PERFORM 1 FROM public.menu WHERE id_business = p_id_business AND id = (e ->> 'id_menu')::bigint AND NOT is_deleted FOR SHARE;
      IF NOT FOUND THEN
        PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', e ->> 'id_menu'), 'menu', (e ->> 'id_menu')::bigint);
      END IF;
      INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared)
      VALUES (p_id_business, (e ->> 'id_menu')::bigint, e -> 'name', (e ->> 'unit')::public.product_unit, false)
      RETURNING id INTO v_id;
      PERFORM public.fn_log(p_id_business, 'product', v_id, 'insert',
        pg_catalog.jsonb_build_object('name', e -> 'name', 'unit', e ->> 'unit', 'is_prepared', false, 'id_invoice', p_id_invoice), p_id_staff, NULL);
    END IF;
    v_ids := v_ids || v_id;
    v_code := e ->> 'barcode';
    IF v_code IS NOT NULL THEN
      SELECT barcode INTO v_had FROM public.product WHERE id_business = p_id_business AND id = v_id;
      IF v_had IS NOT NULL AND v_had <> v_code THEN
        PERFORM public.fn_raise('PRODUCT_HAS_BARCODE', pg_catalog.format('product %s already has another barcode', v_id), 'product', v_id);
      END IF;
      IF v_had IS NULL THEN
        PERFORM 1 FROM public.product WHERE id_business = p_id_business AND barcode = v_code AND NOT is_deleted AND id <> v_id;
        IF FOUND THEN PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', v_id); END IF;
        BEGIN
          UPDATE public.product SET barcode = v_code WHERE id_business = p_id_business AND id = v_id;
        EXCEPTION WHEN unique_violation THEN   -- another tablet gave the code to another product in the same second
          PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', v_id);
        END;
        PERFORM public.fn_log(p_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('barcode', v_code), p_id_staff, NULL);
      END IF;
    END IF;
  END LOOP;

  -- 4. the batches, in the paper's order; cost and cost_base are derived from the total (BATCH TOTAL RULE)
  FOR e, i IN SELECT x.v, x.n FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY x(v, n) LOOP
    INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
    VALUES (p_id_business, v_ids[i], p_id_invoice, (e ->> 'quantity')::numeric, 0, (e ->> 'total')::numeric, 0, 0, (e ->> 'expiry')::date)
    RETURNING id INTO v_batch;
    PERFORM public.fn_log(p_id_business, 'product_finish', v_batch, 'insert', pg_catalog.jsonb_build_object(
      'id_product', v_ids[i], 'quantity', (e ->> 'quantity')::numeric, 'total_cost', (e ->> 'total')::numeric,
      'id_invoice', p_id_invoice), p_id_staff, NULL);
    v_out := v_out || pg_catalog.jsonb_build_object('id_product', v_ids[i], 'id_product_finish', v_batch);
  END LOOP;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) FROM PUBLIC;

-- the lock's WHEN read source: made again without it
DROP TRIGGER trg_product_finish_lock_fields ON public.product_finish;
CREATE TRIGGER trg_product_finish_lock_fields BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_product IS DISTINCT FROM NEW.id_product
                     OR OLD.id_invoice IS DISTINCT FROM NEW.id_invoice OR OLD.quantity IS DISTINCT FROM NEW.quantity
                     OR OLD.cost IS DISTINCT FROM NEW.cost OR OLD.cost_base IS DISTINCT FROM NEW.cost_base
                     OR OLD.total_cost IS DISTINCT FROM NEW.total_cost)
 ) EXECUTE FUNCTION public.fn_product_finish_lock_fields();

-- rpc/receive_stock.sql: without p_source
DROP FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date);
CREATE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric,
  p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; p public.product%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock', pg_catalog.jsonb_build_object(
    'p', p_id_product, 'q', p_quantity, 'c', p_total_cost, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product', p_id_product);
  IF p_id_invoice IS NULL THEN   -- STOCK FROM AN INVOICE RULE (0371); trg_product_finish_not_prepared is the backstop
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', 'stock comes in only on a supplier''s invoice', 'product', p_id_product);
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  -- cost and cost_base are derived from the total by trg_product_finish_set_cost_base (BATCH TOTAL RULE)
  INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_id_invoice, p_quantity, 0, p_total_cost, 0, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'total_cost', p_total_cost, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) TO authenticated;

-- tables/product_finish.sql
ALTER TABLE public.product_finish DROP CONSTRAINT product_finish_source_check;
ALTER TABLE public.product_finish DROP COLUMN source;
DROP TYPE public.batch_source;

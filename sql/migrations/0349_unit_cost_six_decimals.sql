-- 0349_unit_cost_six_decimals
--
-- RUNS ON: both
-- WHAT:    UNIT COST RULE: the cost of ONE unit keeps 6 decimals: product_finish.cost and cost_base and
--          reservation_order.price_buy become numeric(22,6), fn_product_finish_set_cost_base rounds to 6, and list_stock's
--          cost_each shows 6. Every total (a batch, a line, a bill, an invoice, the stock's value) keeps 3, as before.
-- WHY:     owner, 2026-12-15 (inventory audit #5). Example: 50,000 g of flour for $18 is $0.00036 a gram; at 3 decimals that
--          was $0.000, so Inventory said the flour was worth nothing and each sale recorded no cost. 10,000 napkins for $5 at
--          $0.0005 each became $0.001, twice their cost.
-- SAFE:    owner's exception: three columns change type. Wider on both sides of the point, so every saved value stays the same
--          number. No row is recounted: a batch saved before keeps its cost of one until its quantity or total is corrected,
--          and the lines sold from it keep theirs, so every stored total still adds up. An app or a shop PC one version back
--          reads and sends the same numbers; the cloud takes both.
-- MATCHES: sql/tables/product_finish.sql, sql/tables/reservation_order.sql; sql/triggers/fn_product_finish_set_cost_base.sql;
--          sql/rpc/list_stock.sql; sql/RULES.md UNIT COST RULE
-- TESTS:   sql_test/attack/109_unit_cost.sql, sql_test/attack/06_stock.sql (H11)

-- a column named in a trigger's WHEN clause cannot change its type: those triggers are kept as they are written now, dropped,
-- and made again from that text (as 0244 did)
CREATE TEMP TABLE unit_cost_trigger ON COMMIT DROP AS
SELECT DISTINCT t.tgname, t.tgrelid::regclass::text AS tbl, pg_catalog.pg_get_triggerdef(t.oid) AS def, t.tgenabled
  FROM pg_catalog.pg_trigger t
  JOIN pg_catalog.pg_depend d ON d.classid = 'pg_catalog.pg_trigger'::regclass AND d.objid = t.oid AND d.refclassid = 'pg_catalog.pg_class'::regclass
  JOIN pg_catalog.pg_class c ON c.oid = d.refobjid
  JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
  JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid AND a.attnum = d.refobjsubid
 WHERE (c.relname, a.attname) IN (('product_finish', 'cost'), ('product_finish', 'cost_base'), ('reservation_order', 'price_buy'));
DO $$ DECLARE r record; BEGIN FOR r IN SELECT * FROM unit_cost_trigger LOOP EXECUTE pg_catalog.format('DROP TRIGGER %I ON %s', r.tgname, r.tbl); END LOOP; END $$;
ALTER TABLE public.product_finish ALTER COLUMN cost TYPE numeric(22,6), ALTER COLUMN cost_base TYPE numeric(22,6);
ALTER TABLE public.reservation_order ALTER COLUMN price_buy TYPE numeric(22,6);
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT * FROM unit_cost_trigger ORDER BY tbl, tgname LOOP
    EXECUTE r.def;
    IF r.tgenabled <> 'O' THEN
      EXECUTE pg_catalog.format('ALTER TABLE %s %s TRIGGER %I', r.tbl, CASE r.tgenabled WHEN 'D' THEN 'DISABLE' WHEN 'A' THEN 'ENABLE ALWAYS' ELSE 'ENABLE REPLICA' END, r.tgname);
    END IF;
  END LOOP;
END $$;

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
  IF NEW.source = 'purchase' THEN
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

-- rpc/list_stock.sql
CREATE OR REPLACE FUNCTION public.list_stock(p_filter text, p_search text, p_sort text, p_descending boolean, p_language text,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_costs boolean; v_pat text; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'in', 'out') OR p_sort IS NULL
     OR p_sort NOT IN ('name', 'section', 'left', 'cost', 'value', 'expiry') OR p_language IS NULL
     OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter, sort and language, a search of at most 100 characters, an offset of 0 to 100,000',
      NULL, NULL);
  END IF;
  -- the same people read_costs('batch') answers; the order alone would tell which product costs most (COST READ RULE)
  v_costs := public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'receive_stock');
  IF p_sort IN ('cost', 'value') AND NOT v_costs THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports or receive_stock needed to sort by cost', 'staff', l.o_id_staff);
  END IF;
  -- the typed text matches anywhere in the name, in any language; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH live AS (   -- the batches that still hold some: the bar, the soonest expiry, the value
    SELECT f.id_product, pg_catalog.sum(f.quantity) AS held, pg_catalog.sum(f.item_left) AS left_live, pg_catalog.count(*) AS batches,
           pg_catalog.min(f.expiry_date) AS expiry, pg_catalog.round(pg_catalog.sum(f.item_left * f.cost_base), 3) AS value,
           pg_catalog.sum(f.item_left * f.cost_base) AS worth
      FROM public.product_finish f
     WHERE f.id_business = l.o_id_business AND f.item_left > 0
     GROUP BY f.id_product
  ), found AS (
    SELECT p.id, p.name, m.name AS section, p.unit, p.is_active, p.item_left AS left_now,
           COALESCE(LEAST(1, lv.left_live / NULLIF(lv.held, 0)), 0) AS share, COALESCE(lv.batches, 0) AS batches,
           lv.expiry, CASE WHEN v_costs THEN COALESCE(lv.value, 0) END AS value,
           CASE WHEN v_costs AND lv.left_live > 0 THEN pg_catalog.round(lv.worth / lv.left_live, 6) END AS cost_each,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort,
           COALESCE(NULLIF(m.name ->> p_language, ''), NULLIF(m.name ->> 'ar', ''), NULLIF(m.name ->> 'en', ''),
                    NULLIF(m.name ->> 'syr', ''), m.name ->> 'ku') AS section_sort
      FROM public.product p
      JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
      LEFT JOIN live lv ON lv.id_product = p.id
     WHERE p.id_business = l.o_id_business AND NOT p.is_prepared AND NOT p.is_deleted
       AND (v_pat IS NULL OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(p.name) n WHERE n.value ILIKE v_pat))
  ), shown AS (
    SELECT * FROM found WHERE p_filter = 'all' OR (p_filter = 'in') = (left_now > 0)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'left' THEN left_now WHEN 'cost' THEN cost_each WHEN 'value' THEN value END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'left' THEN left_now WHEN 'cost' THEN cost_each WHEN 'value' THEN value END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'expiry' THEN expiry END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'expiry' THEN expiry END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'section', section, 'unit', unit,
              'is_active', is_active, 'left', left_now, 'share', share, 'batches', batches, 'expiry', expiry, 'cost_each', cost_each,
              'value', value) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM found),
              'in', (SELECT pg_catalog.count(*) FROM found WHERE left_now > 0), 'out', (SELECT pg_catalog.count(*) FROM found WHERE left_now <= 0)),
    'batches', (SELECT COALESCE(pg_catalog.sum(batches), 0) FROM shown),
    'value', CASE WHEN v_costs THEN (SELECT COALESCE(pg_catalog.sum(value), 0) FROM shown) END,
    'costs_seen', v_costs)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_stock(text, text, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_stock(text, text, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_stock(text, text, text, boolean, text, integer) TO authenticated;

-- 0124_list_stock
--
-- RUNS ON: both
-- WHAT:    New list_stock: the Inventory table's rows, sorted, filtered, counted and paged in the database, 50 a page
--          (TABLE READ RULE), with each product's left, bar share, live batches, soonest expiry and, for a login allowed
--          to see costs, cost each and value (COST READ RULE). A sort by cost or value without that permission is
--          refused (NO_PERMISSION).
-- WHY:     Owner's decision, 2026-11-27: every table sorts by any column, loads 50 at a time as the person scrolls, and
--          shows how many are loaded of how many (CLAUDE.md STRICT SCREEN RULES 18); the database sorts, so the order
--          is right across every row, not only the 50 loaded. Example: 312 products; sorting the first 50 by value
--          would show chicken as the dearest stock while lamb, worth twice as much, waits in the next 50.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_stock.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_stock.sql
CREATE FUNCTION public.list_stock(p_filter text, p_search text, p_sort text, p_descending boolean, p_language text,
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
           pg_catalog.min(f.expiry_date) AS expiry, pg_catalog.round(pg_catalog.sum(f.item_left * f.cost_base)) AS value
      FROM public.product_finish f
     WHERE f.id_business = l.o_id_business AND f.item_left > 0
     GROUP BY f.id_product
  ), found AS (
    SELECT p.id, p.name, m.name AS section, p.unit, p.is_active, p.item_left AS left_now,
           COALESCE(LEAST(1, lv.left_live / NULLIF(lv.held, 0)), 0) AS share, COALESCE(lv.batches, 0) AS batches,
           lv.expiry, CASE WHEN v_costs THEN COALESCE(lv.value, 0) END AS value,
           CASE WHEN v_costs AND lv.left_live > 0 THEN pg_catalog.round(lv.value / lv.left_live) END AS cost_each,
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

-- 0362_stock_left_from_batches
--
-- RUNS ON: both
-- WHAT:    list_stock reads what is left, and Low, from the batches that still hold some (the live sum), never from
--          the product.item_left cache. The 'in' / 'out' / 'low' filters, the counts and the sort by 'left' follow,
--          since they all read that one value. The cache itself is unchanged: triggers keep it and the nightly
--          recount still repairs it.
-- WHY:     the rest of the row (the bar, the batches, the value, the expired units, the cost each) already came from
--          the batches, so a cache that drifted made the Inventory row disagree with itself: "20 left" over a bar
--          and a value for 8, Low warned or missed on the wrong number, until the nightly recount fixed the cache.
-- SAFE:    a read only; the answer's shape is unchanged, and where the cache was right every number is the same.
-- MATCHES: sql/rpc/list_stock.sql; sql/RULES.md (LOW STOCK RULE)
-- TESTS:   sql_test/attack/111_low_stock_limit.sql (LS11)

-- rpc/list_stock.sql
CREATE OR REPLACE FUNCTION public.list_stock(p_filter text, p_search text, p_sort text, p_descending boolean, p_language text,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_costs boolean; v_pat text; v_out jsonb; v_today date;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'in', 'out', 'low') OR p_sort IS NULL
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

  v_today := public.fn_business_today(l.o_id_business);   -- the business's own day (TIME RULE), never the server's
  WITH live AS (   -- the batches that still hold some: the bar, the soonest expiry, the value
    SELECT f.id_product, pg_catalog.sum(f.quantity) AS held, pg_catalog.sum(f.item_left) AS left_live, pg_catalog.count(*) AS batches,
           pg_catalog.min(f.expiry_date) AS expiry, pg_catalog.round(pg_catalog.sum(f.item_left * f.cost_base), 3) AS value,
           pg_catalog.sum(f.item_left * f.cost_base) AS worth,
           COALESCE(pg_catalog.sum(f.item_left) FILTER (WHERE f.expiry_date < v_today), 0) AS expired_left
      FROM public.product_finish f
     WHERE f.id_business = l.o_id_business AND f.item_left > 0
     GROUP BY f.id_product
  ), found AS (
    SELECT p.id, p.name, m.name AS section, p.unit, p.is_active, COALESCE(lv.left_live, 0) AS left_now, p.low_stock_limit,
           COALESCE(COALESCE(lv.left_live, 0) <= p.low_stock_limit, false) AS is_low,
           COALESCE(LEAST(1, lv.left_live / NULLIF(lv.held, 0)), 0) AS share, COALESCE(lv.batches, 0) AS batches,
           lv.expiry, COALESCE(lv.expired_left, 0) AS expired_left, CASE WHEN v_costs THEN COALESCE(lv.value, 0) END AS value,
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
    SELECT * FROM found WHERE CASE p_filter WHEN 'in' THEN left_now > 0 WHEN 'out' THEN left_now <= 0 WHEN 'low' THEN is_low ELSE true END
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
              'is_active', is_active, 'left', left_now, 'low_stock_limit', low_stock_limit, 'share', share, 'batches', batches, 'expiry', expiry, 'expired_left', expired_left, 'cost_each', cost_each,
              'value', value) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM found),
              'in', (SELECT pg_catalog.count(*) FROM found WHERE left_now > 0), 'out', (SELECT pg_catalog.count(*) FROM found WHERE left_now <= 0),
              'low', (SELECT pg_catalog.count(*) FROM found WHERE is_low)),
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

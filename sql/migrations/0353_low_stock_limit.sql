-- 0353_low_stock_limit
--
-- RUNS ON: both
-- WHAT:    LOW STOCK RULE: product.low_stock_limit, the number at which the owner wants a product marked Low, in its own unit
--          (empty: no warning); set_low_stock_limit sets or clears it; list_stock answers it, with a filter and a count 'low'; a
--          product switched to made in the kitchen loses it (update_product).
-- WHY:     owner, 2026-12-15: "we should have a warning limit; when that number is reached, we should give a warning to the user".
--          Before, the app called Low whatever was under a quarter of its live batches, which the owner could not change.
-- SAFE:    a new, empty column, so its CHECK breaks no saved row (NOT VALID all the same, SAFE CONSTRAINT RULE); a new function;
--          list_stock's answer only gets more keys. A shop PC on the version before never sends the column.
-- MATCHES: sql/tables/product.sql; sql/rpc/set_low_stock_limit.sql, list_stock.sql, update_product.sql
-- TESTS:   sql_test/attack/111_low_stock_limit.sql

ALTER TABLE public.product ADD COLUMN low_stock_limit numeric(14,3) NULL;
ALTER TABLE public.product ADD CONSTRAINT product_low_stock_limit_check
  CHECK (low_stock_limit > 0 AND low_stock_limit < 'Infinity') NOT VALID;

-- rpc/set_low_stock_limit.sql
CREATE FUNCTION public.set_low_stock_limit(p_id_product bigint, p_limit numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old numeric; v_prepared boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_limit IS NOT NULL AND NOT (p_limit > 0 AND p_limit < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'the low stock limit must be more than 0', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_limit, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  SELECT low_stock_limit, is_prepared INTO v_old, v_prepared FROM public.product
   WHERE id_business = l.o_id_business AND id = p_id_product AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF v_prepared AND p_limit IS NOT NULL THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  IF v_old IS DISTINCT FROM p_limit THEN
    UPDATE public.product SET low_stock_limit = p_limit WHERE id_business = l.o_id_business AND id = p_id_product;
    PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update', pg_catalog.jsonb_build_object(
      'old_value', pg_catalog.jsonb_build_object('low_stock_limit', v_old), 'low_stock_limit', p_limit), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'low_stock_limit', p_limit);
END
$$;
ALTER FUNCTION public.set_low_stock_limit(bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_low_stock_limit(bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_low_stock_limit(bigint, numeric) TO authenticated;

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
    SELECT p.id, p.name, m.name AS section, p.unit, p.is_active, p.item_left AS left_now, p.low_stock_limit,
           COALESCE(p.item_left <= p.low_stock_limit, false) AS is_low,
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

-- rpc/update_product.sql
CREATE OR REPLACE FUNCTION public.update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.product p WHERE p.id_business = l.o_id_business AND p.id = p_id_product FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  -- only a changed name is checked, so a row saved before 0123 with an empty name can still be removed
  IF p_name IS DISTINCT FROM v_old -> 'name' AND NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed product is not brought back; add a new one', 'product', p_id_product);
  END IF;
  -- a product moves only into a section still in use (SECTION EMPTY RULE, 0123); one already in a removed section (saved
  -- before 0123) may stay there while it is changed or removed
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu
     AND (NOT is_deleted OR id = (v_old ->> 'id_menu')::bigint) FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  UPDATE public.product SET id_menu = p_id_menu, name = p_name, unit = COALESCE(p_unit, unit), is_prepared = COALESCE(p_is_prepared, is_prepared),
         -- a dish made in the kitchen has no stock, so no low stock limit either (0353)
         low_stock_limit = CASE WHEN COALESCE(p_is_prepared, is_prepared) THEN NULL ELSE low_stock_limit END,
         is_active = COALESCE(p_is_active, is_active), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_product;
  v_id := p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) TO authenticated;

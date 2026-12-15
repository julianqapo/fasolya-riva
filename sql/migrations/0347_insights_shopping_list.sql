-- 0347_insights_shopping_list
--
-- RUNS ON: both
-- WHAT:    insight_shopping_list: the Insights shopping list, what the forecast says to buy for the next 7 or 30 days at
--          each product's cheapest supplier still in use, grouped by supplier, with each supplier's total.
-- WHY:     owner, 2026-12-15: the forecast says how much and the suppliers tab says where; the owner wants one ready order
--          per supplier instead of copying from two tables.
-- SAFE:    a new read only; changes no table, row or existing function. It reads through fn_staff_login('advanced_reports')
--          and insight_forecast, only the login's own business.
-- MATCHES: sql/rpc/insight_shopping_list.sql
-- TESTS:   sql_test/65_insights.sql, sql_test/attack/107_insights.sql

-- rpc/insight_shopping_list.sql
CREATE FUNCTION public.insight_shopping_list(p_days integer)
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
     WHERE f.id_business = l.o_id_business AND f.source = 'purchase' AND f.created_at >= pg_catalog.now() - interval '365 days'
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

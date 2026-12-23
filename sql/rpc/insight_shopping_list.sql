-- insight_shopping_list(p_days integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Shopping list (0356, ADVANCED REPORTS RULE): the order to send, ready made. For each stock product
--            the forecast says to buy for the next p_days (fn_stock_forecast's buy_week or buy_month: the forecast use, less
--            what is left that will be used before it expires), at its cheapest supplier still in use (the same price as
--            insight_suppliers: each supplier's latest price for one unit in the last 365 days, base currency), grouped by
--            supplier, so the owner sends each supplier one list. A product never bought from a supplier is listed apart.
--            Pieces, portions and trays are whole: 2.3 cans to buy become 3.
--            Why: the forecast says how much and the suppliers tab says where; the owner needs both on one paper. Example:
--            Riva needs 220 colas and 40 kg of rice this month; the list says 220 colas from Baghdad Drinks at 420
--            (92,400) and 40 kg of rice from Al-Noor at 1,500 (60,000).
-- INPUTS:    p_days  7 or 30: the days the order is for
-- OUTPUT:    {"suppliers": [{id_supplier, supplier, total, lines: [{id, name, unit, quantity, price, total}]}] largest
--             total first, lines by name; "unassigned": [{id, name, unit, quantity}] products to buy with no supplier
--             price; "total": every supplier's total; "days": p_days}, money in the base currency
-- TABLES:    business, product_finish, invoice, supplier (read), and fn_stock_forecast's
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); 7 or 30 days (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, shoppingList)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.insight_shopping_list(p_days integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_tz text; v_today date; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_days IS NULL OR p_days NOT IN (7, 30) THEN
    PERFORM public.fn_raise('INVALID_VALUE', '7 or 30 days', NULL, NULL);
  END IF;
  SELECT b.timezone INTO v_tz FROM public.business b WHERE b.id = l.o_id_business;
  v_today := (pg_catalog.now() AT TIME ZONE v_tz)::date;

  WITH need AS (   -- what to buy: the forecast's own numbers, counted once for every product (0401), never page by page
    SELECT x.id, x.name, x.unit, x.quantity
      FROM (SELECT f.id, f.name, f.unit, CASE p_days WHEN 7 THEN f.buy_week ELSE f.buy_month END AS quantity
              FROM public.fn_stock_forecast(l.o_id_business, v_tz, v_today) f) x
     WHERE x.quantity > 0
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

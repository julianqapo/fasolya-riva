-- insight_profit(p_from timestamptz, p_sort text, p_descending boolean, p_language text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Profit by item (0346): every product sold since p_from (dishes made to order included), with how
--            many, what customers paid for them, what they cost and the profit, so the owner sees which items earn the
--            money, not only which sell the most. A line counts on the day it was put on the bill; a line cancelled
--            (taken off the bill) is not a sale. The bill's own discount is not split over its dishes: profit here is
--            before bill discounts (Reports shows the discounts).
--            Counted, sorted and paged here, 50 a page (TABLE READ RULE).
--            Why: the item sold most is not always the one that earns most. Example: 300 teas at 250 profit each earn
--            75,000; 40 grills at 6,000 profit each earn 240,000.
-- INPUTS:    p_from        the start of the period the person picked
--            p_sort        'name', 'quantity', 'sales', 'profit' or 'margin'
--            p_descending  true = the largest or last letter first
--            p_language    the language names are sorted in: 'en', 'ar', 'syr' or 'ku'
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, unit, quantity, sales, cost, profit, margin}], "total": products sold,
--            "sales", "cost", "profit": the period's sums}, base currency; margin = profit ÷ sales (0 to 1, null when
--            nothing was charged)
-- TABLES:    product, reservation_order (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); a time, a
--            known sort and language, a direction, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, profit)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.insight_profit(p_from timestamptz, p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_from IS NULL OR p_sort IS NULL OR p_sort NOT IN ('name', 'quantity', 'sales', 'profit', 'margin') OR p_descending IS NULL
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a known sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH per AS (
    SELECT o.id_product, pg_catalog.sum(o.quantity) AS quantity,
           pg_catalog.sum(pg_catalog.round(o.quantity * o.price_sell, 3)) AS sales,
           pg_catalog.sum(pg_catalog.round(o.quantity * o.price_buy, 3)) AS cost
      FROM public.reservation_order o
     WHERE o.id_business = l.o_id_business AND NOT o.is_deleted AND o.created_at >= p_from
     GROUP BY o.id_product
  ), shown AS (
    SELECT p.id, p.name, p.unit, x.quantity, x.sales, x.cost, x.sales - x.cost AS profit,
           CASE WHEN x.sales > 0 THEN pg_catalog.round((x.sales - x.cost) / x.sales, 4) END AS margin,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort
      FROM per x JOIN public.product p ON p.id_business = l.o_id_business AND p.id = x.id_product
  ), ranked AS (
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'quantity' THEN s.quantity WHEN 'sales' THEN s.sales
               WHEN 'profit' THEN s.profit WHEN 'margin' THEN s.margin END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'quantity' THEN s.quantity WHEN 'sales' THEN s.sales
               WHEN 'profit' THEN s.profit WHEN 'margin' THEN s.margin END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit,
              'quantity', quantity, 'sales', sales, 'cost', cost, 'profit', profit, 'margin', margin) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'sales', (SELECT COALESCE(pg_catalog.sum(sales), 0) FROM shown),
    'cost', (SELECT COALESCE(pg_catalog.sum(cost), 0) FROM shown),
    'profit', (SELECT COALESCE(pg_catalog.sum(profit), 0) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_profit(timestamptz, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_profit(timestamptz, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_profit(timestamptz, text, boolean, text, integer) TO authenticated;

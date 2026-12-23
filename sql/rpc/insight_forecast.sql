-- insight_forecast(p_sort text, p_descending boolean, p_language text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Stock forecast (INSIGHT FORECAST RULE, 0355): for every stock product (not a dish made to order),
--            how much the business will use in the next 7 and 30 days, what is left, what to buy, and what will expire
--            before it is used. Counted, sorted and paged here, 50 a page (TABLE READ RULE).
--            The count itself is fn_stock_forecast (0401), the same one the shopping list reads; how it counts is written there.
-- INPUTS:    p_sort        'name', 'left', 'week', 'month', 'buy_week', 'buy_month', 'days_left' or 'expiring'
--            p_descending  true = the largest, latest or last letter first
--            p_language    the language names are sorted in: 'en', 'ar', 'syr' or 'ku'
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, unit, left, daily, week, month, buy_week, buy_month, days_left, expiring, next_expiry,
--             confidence}], "total": products, "today": the business's day, "occasions": [{name, starts, ends}] the
--             occasions in the next 30 days, "counts": {good, rough, none}}
--            daily, week, month, buy_*, days_left and expiring are null when confidence is 'none'; quantities are in the
--            product's unit, rounded to 0.1; days_left is whole days the stock lasts at the forecast (null when no use)
-- TABLES:    business (read), and fn_stock_forecast's: product, product_finish, product_finish_movement (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); a known sort and language, a direction, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, forecast)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.insight_forecast(p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_tz text; v_today date; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_sort IS NULL OR p_sort NOT IN ('name', 'left', 'week', 'month', 'buy_week', 'buy_month', 'days_left', 'expiring')
     OR p_descending IS NULL OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  SELECT b.timezone INTO v_tz FROM public.business b WHERE b.id = l.o_id_business;
  v_today := (pg_catalog.now() AT TIME ZONE v_tz)::date;

  WITH shown AS (   -- every stock product's forecast, with its name in the language asked for (or the first it has)
    SELECT s.id, s.name, s.unit, s.item_left AS left_now, s.daily, s.week, s.month, s.buy_week, s.buy_month, s.days_left,
           s.expiring, s.next_expiry, s.confidence,
           COALESCE(NULLIF(s.name ->> p_language, ''), NULLIF(s.name ->> 'ar', ''), NULLIF(s.name ->> 'en', ''),
                    NULLIF(s.name ->> 'syr', ''), s.name ->> 'ku') AS name_sort
      FROM public.fn_stock_forecast(l.o_id_business, v_tz, v_today) s
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'left' THEN s.left_now WHEN 'week' THEN s.week WHEN 'month' THEN s.month
               WHEN 'buy_week' THEN s.buy_week WHEN 'buy_month' THEN s.buy_month WHEN 'days_left' THEN s.days_left
               WHEN 'expiring' THEN s.expiring END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'left' THEN s.left_now WHEN 'week' THEN s.week WHEN 'month' THEN s.month
               WHEN 'buy_week' THEN s.buy_week WHEN 'buy_month' THEN s.buy_month WHEN 'days_left' THEN s.days_left
               WHEN 'expiring' THEN s.expiring END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit, 'left', left_now,
              'daily', daily, 'week', week, 'month', month, 'buy_week', buy_week, 'buy_month', buy_month, 'days_left', days_left,
              'expiring', expiring, 'next_expiry', next_expiry, 'confidence', confidence) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'today', v_today,
    'occasions', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('name', c.name, 'starts', c.starts, 'ends', c.ends)
                   ORDER BY c.starts, c.name) FROM public.fn_occasions(v_today, v_today + 29) c), '[]'::jsonb),
    'counts', pg_catalog.jsonb_build_object('good', (SELECT pg_catalog.count(*) FROM shown WHERE confidence = 'good'),
              'rough', (SELECT pg_catalog.count(*) FROM shown WHERE confidence = 'rough'),
              'none', (SELECT pg_catalog.count(*) FROM shown WHERE confidence = 'none')))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_forecast(text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_forecast(text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_forecast(text, boolean, text, integer) TO authenticated;

-- 0355_insights
--
-- RUNS ON: both
-- WHAT:    the Insights page (owner, 2026-12-15): a new permission, advanced_reports (access_list id 23), and five reads it
--          opens, plus the occasion calendar they use:
--          - fn_occasions: Ramadan, the two Eids, Christmas, New Year, Nowruz and Easter, each year's days (inner, not granted)
--          - insight_forecast: each stock product's use in the next 7 and 30 days, from the last 28 days and the same days or
--            occasion last year; what to buy; what will expire before it is used
--          - insight_waste: what was damaged or expired in a period, and its cost
--          - insight_profit: each product's sales, cost and profit in a period
--          - insight_busy_hours: the bills of each weekday and hour in a period
--          - insight_suppliers: each product's cheapest supplier, the last price paid, the saving, and silent price rises
-- WHY:     the owner wants to know what to buy before it runs out, what is thrown away, which items earn the money, when the
--          business is busy and who sells each product cheapest. A forecast that compared December with November would be
--          wrong at Christmas, and Ramadan moves every year, so the forecast compares each day with the same day or occasion
--          last year. Its own permission (owner, 2026-12-15): the owner chooses who sees costs, profit and supplier prices.
-- SAFE:    adds one row to the fixed permission list and new functions; changes no table, row or existing function. Every
--          new function reads only, through fn_staff_login('advanced_reports'), and only the login's own business.
-- MATCHES: sql/tables/access_list.sql, sql/rpc/fn_occasions.sql, sql/rpc/insight_forecast.sql, sql/rpc/insight_waste.sql,
--          sql/rpc/insight_profit.sql, sql/rpc/insight_busy_hours.sql, sql/rpc/insight_suppliers.sql
-- TESTS:   sql_test/65_insights.sql, sql_test/attack/109_insights.sql

INSERT INTO public.access_list (id, code, name) VALUES
  (23, 'advanced_reports', '{"en":"Advanced reports","ar":"التقارير المتقدمة","syr":"ܡܘܕܥ̈ܢܘܬܐ ܡܬܩܕܡ̈ܬܐ","ku":"ڕاپۆرتی پێشکەوتوو"}');

-- rpc/fn_occasions.sql
CREATE FUNCTION public.fn_occasions(p_from date, p_to date)
RETURNS TABLE (name text, starts date, ends date)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  WITH g AS (   -- the Gregorian years asked about, one more on each side for occasions that cross a new year
    SELECT y FROM pg_catalog.generate_series(pg_catalog.date_part('year', p_from)::int - 1,
                                             pg_catalog.date_part('year', p_to)::int + 1) y
  ), h AS (     -- the Hijri years whose months fall in those Gregorian years (a Hijri year is 354 or 355 days)
    SELECT hy FROM pg_catalog.generate_series(
      pg_catalog.floor((pg_catalog.date_part('year', p_from) - 1 - 622) * 33.0 / 32)::int,
      pg_catalog.ceil((pg_catalog.date_part('year', p_to) + 1 - 622) * 33.0 / 32)::int + 1) hy
  ), hijri AS ( -- day 1 of a Hijri month: the tabular calendar, as a Julian day number
    SELECT hy, m, pg_catalog.to_date((1 + pg_catalog.ceil(29.5 * (m - 1))::int + (hy - 1) * 354
             + pg_catalog.floor((3 + 11 * hy) / 30.0)::int + 1948439)::text, 'J') AS first_day
      FROM h CROSS JOIN (VALUES (9), (10), (12)) mm(m)
  ), easter AS ( -- the anonymous Gregorian algorithm (Meeus): month and day of Easter Sunday
    SELECT y, pg_catalog.make_date(y, (hh + ll - 7 * mm + 114) / 31, ((hh + ll - 7 * mm + 114) % 31) + 1) AS sunday
      FROM (SELECT y, hh, ll, (y % 19 + 11 * hh + 22 * ll) / 451 AS mm
              FROM (SELECT y, hh, (32 + 2 * (b % 4) + 2 * (c / 4) - hh - c % 4) % 7 AS ll
                      FROM (SELECT y, b, c, (19 * (y % 19) + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30 AS hh
                              FROM (SELECT y, y / 100 AS b, y % 100 AS c FROM g) a) b) c) d
  ), all_days AS (
    SELECT 'ramadan'::text AS name, r.first_day AS starts, s.first_day - 1 AS ends   -- to the eve of the Eid, 29 or 30 days
      FROM hijri r JOIN hijri s ON s.hy = r.hy AND s.m = 10 WHERE r.m = 9
    UNION ALL SELECT 'eid_al_fitr', first_day, first_day + 2 FROM hijri WHERE m = 10
    UNION ALL SELECT 'eid_al_adha', first_day + 9, first_day + 12 FROM hijri WHERE m = 12
    UNION ALL SELECT 'christmas', pg_catalog.make_date(y, 12, 24), pg_catalog.make_date(y, 12, 26) FROM g
    UNION ALL SELECT 'new_year', pg_catalog.make_date(y, 12, 31), pg_catalog.make_date(y + 1, 1, 1) FROM g
    UNION ALL SELECT 'nowruz', pg_catalog.make_date(y, 3, 20), pg_catalog.make_date(y, 3, 22) FROM g
    UNION ALL SELECT 'easter', sunday - 2, sunday + 1 FROM easter
  )
  SELECT name, starts, ends FROM all_days WHERE ends >= p_from AND starts <= p_to ORDER BY starts, name
$$;
ALTER FUNCTION public.fn_occasions(date, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_occasions(date, date) FROM PUBLIC;

-- rpc/insight_forecast.sql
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

  WITH prod AS (   -- the stock products, and the first day each had stock (before it, a day is unknown, not 0)
    SELECT p.id, p.name, p.unit, p.item_left,
           (SELECT pg_catalog.min((f.created_at AT TIME ZONE v_tz)::date) FROM public.product_finish f
             WHERE f.id_business = l.o_id_business AND f.id_product = p.id) AS since,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort
      FROM public.product p
     WHERE p.id_business = l.o_id_business AND NOT p.is_prepared AND NOT p.is_deleted
  ), occ AS (
    SELECT o.name, o.starts, o.ends FROM public.fn_occasions(v_today - 430, v_today + 29) o
  ), cal AS (      -- every day from 430 days ago to 29 days ahead, with its occasion (the shortest one, when two meet)
    SELECT d::date AS day,
           (SELECT o.name FROM occ o WHERE d::date BETWEEN o.starts AND o.ends ORDER BY o.ends - o.starts, o.name LIMIT 1) AS occasion
      FROM pg_catalog.generate_series(v_today - 430, v_today + 29, interval '1 day') d
  ), used AS (     -- use per product and day: sold and used while cooking, reversals (negative rows) taken off
    SELECT f.id_product, (m.created_at AT TIME ZONE v_tz)::date AS day, pg_catalog.sum(m.quantity) AS q
      FROM public.product_finish_movement m
      JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
     WHERE m.id_business = l.o_id_business AND m.type IN ('sold', 'consumed')
       AND m.created_at >= ((v_today - 431)::timestamp AT TIME ZONE v_tz)
     GROUP BY 1, 2
  ), grid AS (     -- each product's past days: its use, or null before its first stock
    SELECT p.id, c.day, c.occasion, CASE WHEN p.since IS NOT NULL AND c.day >= p.since THEN COALESCE(u.q, 0) END AS q
      FROM prod p CROSS JOIN cal c LEFT JOIN used u ON u.id_product = p.id AND u.day = c.day
     WHERE c.day < v_today
  ), win AS (      -- around each past day: its week (3 days on each side) and the 28 usual days before that week
    SELECT g.id, g.day,
           -- the week leaves its occasion days out too: last year's Eid near this date says nothing about a usual day now
           pg_catalog.avg(g.q) FILTER (WHERE g.occasion IS NULL) OVER wk AS wk,
           pg_catalog.count(g.q) FILTER (WHERE g.occasion IS NULL) OVER wk AS wk_n,
           pg_catalog.avg(g.q) FILTER (WHERE g.occasion IS NULL) OVER pre AS pre,
           pg_catalog.count(g.q) FILTER (WHERE g.occasion IS NULL) OVER pre AS pre_n
      FROM grid g
    WINDOW wk AS (PARTITION BY g.id ORDER BY g.day ROWS BETWEEN 3 PRECEDING AND 3 FOLLOWING),
           pre AS (PARTITION BY g.id ORDER BY g.day ROWS BETWEEN 31 PRECEDING AND 4 PRECEDING)
  ), base AS (     -- the usual day: the last 28 days without their occasion days (all 28 when fewer than 7 are left)
    SELECT g.id,
           COALESCE(CASE WHEN pg_catalog.count(g.q) FILTER (WHERE g.occasion IS NULL) >= 7
                         THEN pg_catalog.avg(g.q) FILTER (WHERE g.occasion IS NULL) END,
                    CASE WHEN pg_catalog.count(g.q) >= 7 THEN pg_catalog.avg(g.q) END) AS rate
      FROM grid g WHERE g.day >= v_today - 28 GROUP BY g.id
  ), coming AS (   -- the occasions of the next 30 days, and the same occasion's days last year
    SELECT o.name, o.starts, o.ends, lo.starts AS ly_starts, lo.ends AS ly_ends
      FROM occ o
      LEFT JOIN LATERAL (SELECT x.starts, x.ends FROM occ x WHERE x.name = o.name AND x.starts BETWEEN o.starts - 400 AND o.starts - 300
                          ORDER BY x.starts DESC LIMIT 1) lo ON true
     WHERE o.ends >= v_today AND o.starts <= v_today + 29
  ), occ_ratio AS ( -- per product and coming occasion: last year's use per day in it, against the 28 usual days before it
    SELECT c.name, w.id,
           CASE WHEN w.pre_n >= 14 AND w.pre > 0 AND d.n >= 1 THEN d.q / w.pre END AS ratio
      FROM coming c
      JOIN win w ON w.day = c.ly_starts
      CROSS JOIN LATERAL (SELECT pg_catalog.avg(g.q) AS q, pg_catalog.count(g.q) AS n FROM grid g
                           WHERE g.id = w.id AND g.day BETWEEN c.ly_starts AND c.ly_ends) d
  ), factor AS (   -- each product's next 30 days: day 1 is today
    SELECT p.id, (c.day - v_today + 1) AS n,
           LEAST(5, GREATEST(0.2, COALESCE(
             CASE WHEN c.occasion IS NOT NULL THEN (SELECT r.ratio FROM occ_ratio r WHERE r.id = p.id AND r.name = c.occasion) END,
             CASE WHEN w.wk_n >= 4 AND w.pre_n >= 14 AND w.pre > 0 THEN w.wk / w.pre END,
             1))) AS m
      FROM prod p
      JOIN cal c ON c.day >= v_today
      LEFT JOIN win w ON w.id = p.id AND w.day = c.day - 364
  ), cum AS (      -- the forecast use from today to the end of day n
    SELECT f.id, f.n, b.rate * pg_catalog.sum(f.m) OVER (PARTITION BY f.id ORDER BY f.n) AS upto
      FROM factor f JOIN base b ON b.id = f.id
  ), live AS (     -- the batches that still hold some, soonest expiry first (FEFO), with what is left up to each
    SELECT f.id_product, f.expiry_date,
           pg_catalog.sum(f.item_left) OVER (PARTITION BY f.id_product ORDER BY f.expiry_date NULLS LAST, f.id) AS left_upto
      FROM public.product_finish f
     WHERE f.id_business = l.o_id_business AND f.item_left > 0
  ), waste AS (    -- what is still there on a batch's expiry day, after the use until then: the most of it is thrown away
    SELECT lv.id_product,
           GREATEST(0, pg_catalog.max(lv.left_upto - CASE
             WHEN lv.expiry_date < v_today THEN 0
             WHEN lv.expiry_date - v_today + 1 <= 30 THEN (SELECT c.upto FROM cum c WHERE c.id = lv.id_product AND c.n = lv.expiry_date - v_today + 1)
             ELSE (SELECT c.upto FROM cum c WHERE c.id = lv.id_product AND c.n = 30)
                  + (SELECT b.rate FROM base b WHERE b.id = lv.id_product) * (lv.expiry_date - v_today + 1 - 30) END)) AS expiring,
           pg_catalog.min(lv.expiry_date) FILTER (WHERE lv.expiry_date >= v_today) AS next_expiry
      FROM live lv WHERE lv.expiry_date IS NOT NULL GROUP BY lv.id_product
  ), res AS (
    SELECT p.id, p.name, p.unit, p.item_left AS left_now, p.name_sort, w.next_expiry, b.rate,
           CASE WHEN b.rate IS NULL THEN 'none' WHEN p.since <= v_today - 393 THEN 'good' ELSE 'rough' END AS confidence,
           (SELECT c.upto FROM cum c WHERE c.id = p.id AND c.n = 7) AS week,
           (SELECT c.upto FROM cum c WHERE c.id = p.id AND c.n = 30) AS month,
           CASE WHEN b.rate IS NOT NULL THEN COALESCE(w.expiring, 0) END AS expiring
      FROM prod p LEFT JOIN base b ON b.id = p.id LEFT JOIN waste w ON w.id_product = p.id
  ), shown AS (
    SELECT r.id, r.name, r.unit, r.left_now, r.name_sort, r.next_expiry, r.confidence,
           pg_catalog.round(r.rate, 1) AS daily, pg_catalog.round(r.week, 1) AS week, pg_catalog.round(r.month, 1) AS month,
           -- no forecast: nothing to buy or throw away is said (GREATEST and LEAST skip a null, so each is guarded)
           CASE WHEN r.rate IS NOT NULL THEN
             pg_catalog.round(GREATEST(0, r.week - GREATEST(0, r.left_now - LEAST(r.expiring, GREATEST(r.left_now, 0)))), 1) END AS buy_week,
           CASE WHEN r.rate IS NOT NULL THEN
             pg_catalog.round(GREATEST(0, r.month - GREATEST(0, r.left_now - LEAST(r.expiring, GREATEST(r.left_now, 0)))), 1) END AS buy_month,
           CASE WHEN r.month > 0 THEN pg_catalog.floor(GREATEST(r.left_now, 0) / (r.month / 30))::int END AS days_left,
           CASE WHEN r.rate IS NOT NULL THEN pg_catalog.round(LEAST(r.expiring, GREATEST(r.left_now, 0)), 1) END AS expiring
      FROM res r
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
                   ORDER BY c.starts, c.name) FROM coming c), '[]'::jsonb),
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

-- rpc/insight_waste.sql
CREATE FUNCTION public.insight_waste(p_from timestamptz, p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_from IS NULL OR p_sort IS NULL OR p_sort NOT IN ('name', 'damaged', 'expired', 'quantity', 'cost') OR p_descending IS NULL
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a known sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH mv AS (
    SELECT f.id_product, m.type, m.quantity, pg_catalog.round(m.quantity * f.cost_base, 3) AS cost
      FROM public.product_finish_movement m
      JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
     WHERE m.id_business = l.o_id_business AND m.type IN ('damaged', 'write_off') AND m.created_at >= p_from
  ), per AS (
    SELECT mv.id_product,
           pg_catalog.sum(mv.quantity) FILTER (WHERE mv.type = 'damaged') AS damaged,
           pg_catalog.sum(mv.quantity) FILTER (WHERE mv.type = 'write_off') AS expired,
           pg_catalog.sum(mv.quantity) AS quantity, pg_catalog.sum(mv.cost) AS cost,
           pg_catalog.sum(mv.cost) FILTER (WHERE mv.type = 'damaged') AS damaged_cost,
           pg_catalog.sum(mv.cost) FILTER (WHERE mv.type = 'write_off') AS expired_cost
      FROM mv GROUP BY mv.id_product
  ), shown AS (    -- a product whose waste was all undone in the period is not shown
    SELECT p.id, p.name, p.unit, COALESCE(x.damaged, 0) AS damaged, COALESCE(x.expired, 0) AS expired, x.quantity, x.cost,
           x.damaged_cost, x.expired_cost,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort
      FROM per x JOIN public.product p ON p.id_business = l.o_id_business AND p.id = x.id_product
     WHERE x.quantity <> 0
  ), ranked AS (
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'damaged' THEN s.damaged WHEN 'expired' THEN s.expired
               WHEN 'quantity' THEN s.quantity WHEN 'cost' THEN s.cost END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'damaged' THEN s.damaged WHEN 'expired' THEN s.expired
               WHEN 'quantity' THEN s.quantity WHEN 'cost' THEN s.cost END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit,
              'damaged', damaged, 'expired', expired, 'quantity', quantity, 'cost', cost) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'cost', (SELECT COALESCE(pg_catalog.sum(cost), 0) FROM per),
    'damaged_cost', (SELECT COALESCE(pg_catalog.sum(damaged_cost), 0) FROM per),
    'expired_cost', (SELECT COALESCE(pg_catalog.sum(expired_cost), 0) FROM per))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) TO authenticated;

-- rpc/insight_profit.sql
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

-- rpc/insight_busy_hours.sql
CREATE FUNCTION public.insight_busy_hours(p_from timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_tz text; v_start date; v_today date; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  -- the weekdays are counted day by day, so the period has a floor: "this year" is the longest the screen asks
  IF p_from IS NULL OR p_from = '-infinity' OR p_from < pg_catalog.now() - interval '10 years' OR p_from > pg_catalog.now() THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time in the last 10 years', NULL, NULL);
  END IF;
  SELECT b.timezone INTO v_tz FROM public.business b WHERE b.id = l.o_id_business;
  v_today := (pg_catalog.now() AT TIME ZONE v_tz)::date;
  v_start := (p_from AT TIME ZONE v_tz)::date;

  WITH bills AS (
    SELECT pg_catalog.date_part('isodow', r.created_at AT TIME ZONE v_tz)::int AS weekday,
           pg_catalog.date_part('hour', r.created_at AT TIME ZONE v_tz)::int AS hour, r.final_total
      FROM public.reservation r
     WHERE r.id_business = l.o_id_business AND r.created_at >= p_from AND r.total > 0
  ), cells AS (
    SELECT weekday, hour, pg_catalog.count(*) AS bills, pg_catalog.sum(final_total) AS sales FROM bills GROUP BY 1, 2
  ), days AS (
    SELECT pg_catalog.date_part('isodow', d)::int AS weekday, pg_catalog.count(*) AS n
      FROM pg_catalog.generate_series(v_start, v_today, interval '1 day') d GROUP BY 1
  )
  SELECT pg_catalog.jsonb_build_object(
    'cells', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('weekday', weekday, 'hour', hour, 'bills', bills,
               'sales', sales) ORDER BY weekday, hour) FROM cells), '[]'::jsonb),
    'weekdays', (SELECT pg_catalog.jsonb_object_agg(w::text, COALESCE((SELECT n FROM days WHERE days.weekday = w), 0))
                   FROM pg_catalog.generate_series(1, 7) w),
    'bills', (SELECT COALESCE(pg_catalog.sum(bills), 0) FROM cells),
    'sales', (SELECT COALESCE(pg_catalog.sum(sales), 0) FROM cells))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_busy_hours(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_busy_hours(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_busy_hours(timestamptz) TO authenticated;

-- rpc/insight_suppliers.sql
CREATE FUNCTION public.insight_suppliers(p_filter text, p_sort text, p_descending boolean, p_language text, p_offset integer)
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
     WHERE f.id_business = l.o_id_business AND f.source = 'purchase' AND f.created_at >= pg_catalog.now() - interval '365 days'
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


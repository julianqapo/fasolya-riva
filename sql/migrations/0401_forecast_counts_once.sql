-- 0401_forecast_counts_once
--
-- RUNS ON: both
-- WHAT:    INSIGHT FORECAST RULE point 5: the stock forecast is counted by one new inner function, fn_stock_forecast, whose work
--          grows in step with the products. insight_forecast sorts and pages it; insight_shopping_list reads it once.
--          Every number, order and page stays exactly as it was.
-- WHY:     Review, 2026-12-23: the forecast looked each product's days up by reading every product's days again (the coming
--          occasions' factors once per product and occasion day, the 30-day use once per product and per batch), so three times
--          the products took nine times as long, and worst of all with Ramadan coming; the shopping list counted all of it
--          again for each 50 products. A staff read holds the business lock (fn_staff_login), so the whole shop waited.
--          Example: 300 products, the week before Christmas: the owner opens Insights at 8 pm; for the 10 seconds until the
--          shop PC gives up, no waiter's order is sent and no table can pay, and the owner still sees no forecast.
-- SAFE:    Reads only: no table, row, input or output changes, so a shop PC one version back and every app work as before.
--          Compared with the old function on 371 different days and four sets of rows: the same answers to the last digit.
-- MATCHES: sql/rpc/fn_stock_forecast.sql, sql/rpc/insight_forecast.sql, sql/rpc/insight_shopping_list.sql
-- TESTS:   sql_test/65_insights.sql, sql_test/attack/109_insights.sql (IN05, IN06)

-- sql/rpc/fn_stock_forecast.sql
CREATE FUNCTION public.fn_stock_forecast(p_id_business bigint, p_timezone text, p_today date)
RETURNS TABLE (id bigint, name jsonb, unit text, item_left numeric, daily numeric, week numeric, month numeric, buy_week numeric,
               buy_month numeric, days_left integer, expiring numeric, next_expiry date, confidence text)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH prod AS (   -- the stock products, and the first day each had stock (before it, a day is unknown, not 0)
    SELECT p.id, p.name, p.unit::text AS unit, p.item_left,
           (SELECT pg_catalog.min((f.created_at AT TIME ZONE p_timezone)::date) FROM public.product_finish f
             WHERE f.id_business = p_id_business AND f.id_product = p.id) AS since
      FROM public.product p
     WHERE p.id_business = p_id_business AND NOT p.is_prepared AND NOT p.is_deleted
  ), occ AS (
    SELECT o.name, o.starts, o.ends FROM public.fn_occasions(p_today - 430, p_today + 29) o
  ), cal AS (      -- every day from 430 days ago to 29 days ahead, with its occasion (the shortest one, when two meet)
    SELECT d::date AS day,
           (SELECT o.name FROM occ o WHERE d::date BETWEEN o.starts AND o.ends ORDER BY o.ends - o.starts, o.name LIMIT 1) AS occasion
      FROM pg_catalog.generate_series(p_today - 430, p_today + 29, interval '1 day') d
  ), used AS (     -- use per product and day: sold and used while cooking, reversals (negative rows) taken off
    SELECT f.id_product, (m.created_at AT TIME ZONE p_timezone)::date AS day, pg_catalog.sum(m.quantity) AS q
      FROM public.product_finish_movement m
      JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
     WHERE m.id_business = p_id_business AND m.type IN ('sold', 'consumed')
       AND m.created_at >= ((p_today - 431)::timestamp AT TIME ZONE p_timezone)
     GROUP BY 1, 2
  ), grid AS (     -- each product's past days: its use, or null before its first stock. Put together, never joined (SPEED)
    SELECT x.id, x.day, pg_catalog.max(x.occasion) AS occasion,
           CASE WHEN pg_catalog.bool_or(x.known) THEN pg_catalog.sum(x.q) END AS q
      FROM (SELECT p.id, c.day, c.occasion, p.since IS NOT NULL AND c.day >= p.since AS known, 0::numeric AS q
              FROM prod p CROSS JOIN cal c WHERE c.day < p_today
            UNION ALL
            SELECT u.id_product, u.day, NULL, NULL, u.q FROM used u) x
     GROUP BY x.id, x.day
    HAVING pg_catalog.count(x.known) > 0   -- only a stock product's own past days
  ), win AS (      -- around each past day: its week (3 days on each side) and the 28 usual days before that week
    SELECT g.id, g.day, g.occasion, g.q,
           -- the week leaves its occasion days out too: last year's Eid near this date says nothing about a usual day now
           pg_catalog.avg(g.q) FILTER (WHERE g.occasion IS NULL) OVER wk AS wk,
           pg_catalog.count(g.q) FILTER (WHERE g.occasion IS NULL) OVER wk AS wk_n,
           pg_catalog.avg(g.q) FILTER (WHERE g.occasion IS NULL) OVER pre AS pre,
           pg_catalog.count(g.q) FILTER (WHERE g.occasion IS NULL) OVER pre AS pre_n
      FROM grid g
    WINDOW wk AS (PARTITION BY g.id ORDER BY g.day ROWS BETWEEN 3 PRECEDING AND 3 FOLLOWING),
           pre AS (PARTITION BY g.id ORDER BY g.day ROWS BETWEEN 31 PRECEDING AND 4 PRECEDING)
  ), past AS (     -- one row per product
    SELECT w.id,
           -- the usual day: the last 28 days without their occasion days (all 28 when fewer than 7 are left)
           COALESCE(CASE WHEN pg_catalog.count(w.q) FILTER (WHERE w.day >= p_today - 28 AND w.occasion IS NULL) >= 7
                         THEN pg_catalog.avg(w.q) FILTER (WHERE w.day >= p_today - 28 AND w.occasion IS NULL) END,
                    CASE WHEN pg_catalog.count(w.q) FILTER (WHERE w.day >= p_today - 28) >= 7
                         THEN pg_catalog.avg(w.q) FILTER (WHERE w.day >= p_today - 28) END) AS rate,
           -- the week around the same weekday 52 weeks before each of the next 30 days: place 1 is today's
           pg_catalog.array_agg(CASE WHEN w.wk_n >= 4 AND w.pre_n >= 14 AND w.pre > 0 THEN w.wk / w.pre END ORDER BY w.day)
             FILTER (WHERE w.day BETWEEN p_today - 364 AND p_today - 335) AS last_year
      FROM win w GROUP BY w.id
  ), coming AS (   -- the occasions of the next 30 days, and the same occasion's days last year
    SELECT o.name, lo.starts AS ly_starts, lo.ends AS ly_ends
      FROM occ o
      JOIN LATERAL (SELECT x.starts, x.ends FROM occ x WHERE x.name = o.name AND x.starts BETWEEN o.starts - 400 AND o.starts - 300
                     ORDER BY x.starts DESC LIMIT 1) lo ON true
     WHERE o.ends >= p_today AND o.starts <= p_today + 29
  ), feast AS (    -- one row per product: each coming occasion's factor, last year's use per day in it against the 28 usual days before it
    SELECT r.id, pg_catalog.jsonb_object_agg(r.name, r.ratio) AS factors
      FROM (SELECT w.id, c.name,
                   CASE WHEN pg_catalog.max(w.pre_n) FILTER (WHERE w.day = c.ly_starts) >= 14
                         AND pg_catalog.max(w.pre) FILTER (WHERE w.day = c.ly_starts) > 0 AND pg_catalog.count(w.q) >= 1
                        THEN pg_catalog.avg(w.q) / pg_catalog.max(w.pre) FILTER (WHERE w.day = c.ly_starts) END AS ratio
              FROM coming c JOIN win w ON w.day BETWEEN c.ly_starts AND c.ly_ends
             GROUP BY w.id, c.name) r
     GROUP BY r.id
  ), cum AS (      -- one row per product: upto[n] is the forecast use from today to the end of day n (day 1 is today)
    SELECT f.id, f.rate, pg_catalog.array_agg(f.rate * f.m ORDER BY f.n) AS upto
      FROM (SELECT h.id, h.rate, c.day - p_today + 1 AS n,
                   pg_catalog.sum(LEAST(5, GREATEST(0.2, COALESCE((e.factors ->> c.occasion)::numeric, h.last_year[c.day - p_today + 1], 1))))
                     OVER (PARTITION BY h.id ORDER BY c.day) AS m
              FROM past h LEFT JOIN feast e ON e.id = h.id CROSS JOIN cal c
             WHERE c.day >= p_today) f
     GROUP BY f.id, f.rate
  ), live AS (     -- the batches that still hold some, soonest expiry first (FEFO), with what is left up to each
    SELECT f.id_product, f.expiry_date,
           pg_catalog.sum(f.item_left) OVER (PARTITION BY f.id_product ORDER BY f.expiry_date NULLS LAST, f.id) AS left_upto
      FROM public.product_finish f
     WHERE f.id_business = p_id_business AND f.item_left > 0
  ), waste AS (    -- what is still there on a batch's expiry day, after the use until then: the most of it is thrown away
    SELECT lv.id_product,
           GREATEST(0, pg_catalog.max(lv.left_upto - CASE
             WHEN lv.expiry_date < p_today THEN 0
             WHEN lv.expiry_date - p_today + 1 <= 30 THEN c.upto[lv.expiry_date - p_today + 1]
             ELSE c.upto[30] + c.rate * (lv.expiry_date - p_today + 1 - 30) END)) AS expiring,
           pg_catalog.min(lv.expiry_date) FILTER (WHERE lv.expiry_date >= p_today) AS next_expiry
      FROM live lv JOIN cum c ON c.id = lv.id_product WHERE lv.expiry_date IS NOT NULL GROUP BY lv.id_product
  ), res AS (
    SELECT p.id, p.name, p.unit, p.item_left, w.next_expiry, c.rate, c.upto[7] AS week, c.upto[30] AS month,
           CASE WHEN c.rate IS NULL THEN 'none' WHEN p.since <= p_today - 393 THEN 'good' ELSE 'rough' END AS confidence,
           CASE WHEN c.rate IS NOT NULL THEN COALESCE(w.expiring, 0) END AS expiring
      FROM prod p LEFT JOIN cum c ON c.id = p.id LEFT JOIN waste w ON w.id_product = p.id
  )
  SELECT r.id, r.name, r.unit, r.item_left,
         pg_catalog.round(r.rate, 1), pg_catalog.round(r.week, 1), pg_catalog.round(r.month, 1),
         -- no forecast: nothing to buy or throw away is said (GREATEST and LEAST skip a null, so each is guarded)
         CASE WHEN r.rate IS NOT NULL THEN
           pg_catalog.round(GREATEST(0, r.week - GREATEST(0, r.item_left - LEAST(r.expiring, GREATEST(r.item_left, 0)))), 1) END,
         CASE WHEN r.rate IS NOT NULL THEN
           pg_catalog.round(GREATEST(0, r.month - GREATEST(0, r.item_left - LEAST(r.expiring, GREATEST(r.item_left, 0)))), 1) END,
         CASE WHEN r.month > 0 THEN pg_catalog.floor(GREATEST(r.item_left, 0) / (r.month / 30))::int END,
         CASE WHEN r.rate IS NOT NULL THEN pg_catalog.round(LEAST(r.expiring, GREATEST(r.item_left, 0)), 1) END,
         r.next_expiry, r.confidence
    FROM res r
$$;
ALTER FUNCTION public.fn_stock_forecast(bigint, text, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_stock_forecast(bigint, text, date) FROM PUBLIC;

-- sql/rpc/insight_forecast.sql
CREATE OR REPLACE FUNCTION public.insight_forecast(p_sort text, p_descending boolean, p_language text, p_offset integer)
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

-- sql/rpc/insight_shopping_list.sql
CREATE OR REPLACE FUNCTION public.insight_shopping_list(p_days integer)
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

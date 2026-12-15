-- insight_forecast(p_sort text, p_descending boolean, p_language text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Stock forecast (INSIGHT FORECAST RULE, 0346): for every stock product (not a dish made to order),
--            how much the business will use in the next 7 and 30 days, what is left, what to buy, and what will expire
--            before it is used. Counted, sorted and paged here, 50 a page (TABLE READ RULE).
--            How it counts, for each product:
--            1. Use = units sold or used while cooking (movements 'sold' and 'consumed', their reversals taken off), per
--               day of the business's own time zone. Damage, write-offs and returns are not use: they are waste.
--            2. The usual day = the average use of the last 28 days, the occasion days among them left out, so last
--               week's Eid never makes next week look busy. Fewer than 7 days of history: no forecast ('none').
--            3. Each of the next 30 days gets a factor from last year, never from the month before:
--               - a day of an occasion (fn_occasions: Ramadan, the Eids, Christmas, New Year, Nowruz, Easter) = how much
--                 more or less was used per day in the same occasion last year, against the 28 usual days before it;
--               - any other day = the week around the same weekday 52 weeks ago, against the 28 days before that week,
--                 the occasion days of both left out (at least 4 days of that week and 14 of those 28 known).
--               No history there: 1 (the usual day). A factor stays between 0.2 and 5, so one odd day never makes a
--               forecast ten times too big.
--               Why: December next to November says nothing about December. Example: a café sells 40 colas a day in
--               November and 70 between Christmas and New Year; with last December's factor the forecast for the last
--               week of December is 70 a day, not 40.
--            4. A forecast is 'good' once the product has a year and 28 days of history (every factor came from last
--               year), else 'rough'.
--            5. Expiry: the live batches are used soonest expiry first (FEFO, as fn_place_order_line sells them); what a
--               batch still holds on its expiry day, after the forecast use until then, is expected to be thrown away.
--               What to buy counts only the stock that will be used: buy = forecast − (left − expected to expire).
-- INPUTS:    p_sort        'name', 'left', 'week', 'month', 'buy_week', 'buy_month', 'days_left' or 'expiring'
--            p_descending  true = the largest, latest or last letter first
--            p_language    the language names are sorted in: 'en', 'ar', 'syr' or 'ku'
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, unit, left, daily, week, month, buy_week, buy_month, days_left, expiring, next_expiry,
--             confidence}], "total": products, "today": the business's day, "occasions": [{name, starts, ends}] the
--             occasions in the next 30 days, "counts": {good, rough, none}}
--            daily, week, month, buy_*, days_left and expiring are null when confidence is 'none'; quantities are in the
--            product's unit, rounded to 0.1; days_left is whole days the stock lasts at the forecast (null when no use)
-- TABLES:    business, product, product_finish, product_finish_movement (read)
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

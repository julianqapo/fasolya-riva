-- fn_stock_forecast(p_id_business bigint, p_timezone text, p_today date) RETURNS TABLE (id, name, unit, item_left, daily, week,
--                   month, buy_week, buy_month, days_left, expiring, next_expiry, confidence)
--
-- RUNS ON:   both
-- PURPOSE:   INSIGHT FORECAST RULE: the stock forecast itself, one row per stock product (not a dish made to order): how much
--            the business will use in the next 7 and 30 days, what is left, what to buy, and what will expire before it is
--            used. insight_forecast sorts and pages it, insight_shopping_list makes the order from it: one count, never two.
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
-- SPEED:     the work grows in step with the products, never with their square (0401). Every step reads the step before it
--            once and gives one row per product (its days sit in arrays: last_year, upto), so no step looks a product up by
--            reading all the products' days again. The past days and the use are put together (UNION ALL and one GROUP BY),
--            never joined: a join would be fast or a square, as the planner guesses, and on the cloud it guesses from every
--            business's rows. Why it matters: a staff read holds the business lock (fn_staff_login), so while it counts, no
--            tablet of that business can send an order or take a payment. Example: written with look-ups, it took 14 seconds
--            for 300 products and over 2 minutes for 1,000; the shop PC gives up after 10, and every waiter waited meanwhile.
-- INPUTS:    p_id_business  the business (from the caller's login)
--            p_timezone     its time zone (business.timezone)
--            p_today        its day today
-- OUTPUT:    quantities in the product's unit, rounded to 0.1; daily, week, month, buy_*, days_left and expiring are null
--            when confidence is 'none'; days_left is whole days the stock lasts at the forecast (null when no use). No order.
-- TABLES:    product, product_finish, product_finish_movement (read)
-- LOCKS:     none of its own (a read); its callers' fn_staff_login holds the business lock
-- CHECKS:    none of its own: its callers check the login and give its business
-- CALLED BY: insight_forecast, insight_shopping_list
-- ACCESS:    not granted to any login (an inner function: it takes the business as an input). SET search_path = ''. Writes
--            nothing.
-- ERRORS:    none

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

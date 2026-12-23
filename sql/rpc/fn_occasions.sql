-- fn_occasions(p_from date, p_to date) RETURNS TABLE (name text, starts date, ends date)
--
-- RUNS ON:   both
-- PURPOSE:   INSIGHT OCCASION RULE (0355): the holidays and occasions that change what a business sells, each with its
--            first and last day, for every year that touches p_from .. p_to. The Insights forecast compares a coming
--            occasion with the same occasion last year, never with the month before it.
--            Why by the occasion and not by the month: Ramadan and the two Eids move about 11 days earlier every year.
--            Example: Ramadan 2026 began on 18 February and Ramadan 2027 on 8 February; a forecast for February 2027 that
--            looked at February 2026 alone would miss the ten Ramadan days it did not have.
--            The Islamic dates come from the tabular Hijri calendar, which can differ from the moon seen in a country by
--            a day; Easter is the Western (Gregorian) Easter, which the Chaldean and Assyrian churches of Iraq keep.
-- OCCASIONS: ramadan      the whole month, to the eve of the Eid (29 or 30 days)
--            eid_al_fitr  1 to 3 Shawwal
--            eid_al_adha  10 to 13 Dhu al-Hijjah
--            christmas    24 to 26 December
--            new_year     31 December to 1 January
--            nowruz       20 to 22 March
--            easter       Good Friday to Easter Monday
-- INPUTS:    p_from, p_to  the days asked about (p_from <= p_to); an occasion is in the answer when one of its days is
-- OUTPUT:    one row per occasion and year, in date order
-- TABLES:    none (a calendar)
-- LOCKS:     none
-- CHECKS:    none (a calendar; it reads no row and no login)
-- CALLED BY: fn_stock_forecast (the forecast's factors), insight_forecast (the occasions it lists)
-- ACCESS:    not granted to any login (an inner function). IMMUTABLE: the same days always give the same answer.
-- ERRORS:    none (days out of order give no rows)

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

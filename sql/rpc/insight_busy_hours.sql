-- insight_busy_hours(p_from timestamptz) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Busy hours (0355): when the business is busy, so the owner can plan staff and stock: for each day
--            of the week and hour of the business's own time zone, the bills opened since p_from (with something on them)
--            and what they came to, and how many of that weekday the period held, so the screen shows an average day,
--            never a weekday that simply came up more often.
--            Why: a busy Friday evening and a quiet Tuesday need different staff. Example: 4 Fridays with 30 bills between
--            20:00 and 21:00 show 7.5 a Friday, beside 2 a Tuesday.
-- INPUTS:    p_from   the start of the period the person picked
-- OUTPUT:    {"cells": [{weekday (1 Monday … 7 Sunday), hour (0 to 23), bills, sales}] only the hours that had a bill,
--             "weekdays": {"1": how many Mondays the period held, …, "7": …}, "bills", "sales"}, base currency.
--            A bill counts at the hour it was opened; sales = what it came to (final_total).
-- TABLES:    business, reservation (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); a time, at most
--            10 years ago, never ahead (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, busyHours)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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

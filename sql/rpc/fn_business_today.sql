-- fn_business_today(p_id_business bigint) RETURNS date
--
-- RUNS ON:   both
-- PURPOSE:   "Today" for a business, in its own time zone (TIME RULE). Never CURRENT_DATE, which is
--            the server's date: the cloud runs in UTC, so at 01:00 in Baghdad it is still yesterday.
-- INPUTS:    p_id_business
-- OUTPUT:    the business's local date now.
-- TABLES:    business (read)
-- LOCKS:     none (reads one row, decides nothing)
-- CHECKS:    none (an unknown business returns NULL)
-- CALLED BY: expiry warnings, gift wish month check, the nightly job, reports.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    none.

CREATE FUNCTION public.fn_business_today(p_id_business bigint)
RETURNS date
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (pg_catalog.now() AT TIME ZONE b.timezone)::date FROM public.business b WHERE b.id = p_id_business
$$;
ALTER FUNCTION public.fn_business_today(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_today(bigint) FROM PUBLIC;

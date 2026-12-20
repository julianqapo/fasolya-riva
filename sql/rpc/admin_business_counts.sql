-- admin_business_counts() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's overview (owner, 2026-12-20): how many businesses there are, how many pay, are in their free
--            month, are unpaid or closed, how many worked in the last 7 days, and how many signed up in the last 7 and 30
--            days; in all and for each business type. Counted from fn_admin_businesses, so each number matches the list
--            filtered the same way.
-- INPUTS:    none
-- OUTPUT:    {"all": {total, paid, free, unpaid, closed, active, signed_up_7d, signed_up_30d},
--            "by_type": {"restaurant": {the same}, ...}} (every type, with zeros when it has no business)
-- TABLES:    through fn_admin_businesses, business_type (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false))
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_business_counts()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_out jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  WITH b AS (SELECT * FROM public.fn_admin_businesses()),
  per AS (
    SELECT t.name AS business_type,
           pg_catalog.jsonb_build_object(
             'total', pg_catalog.count(b.id),
             'paid', pg_catalog.count(b.id) FILTER (WHERE b.status = 'paid'),
             'free', pg_catalog.count(b.id) FILTER (WHERE b.status = 'free'),
             'unpaid', pg_catalog.count(b.id) FILTER (WHERE b.status = 'unpaid'),
             'closed', pg_catalog.count(b.id) FILTER (WHERE b.status = 'closed'),
             'active', pg_catalog.count(b.id) FILTER (WHERE b.is_active),
             'signed_up_7d', pg_catalog.count(b.id) FILTER (WHERE b.created_at > pg_catalog.now() - interval '7 days'),
             'signed_up_30d', pg_catalog.count(b.id) FILTER (WHERE b.created_at > pg_catalog.now() - interval '30 days')) AS c
      FROM public.business_type t LEFT JOIN b ON b.business_type = t.name
     GROUP BY t.name
  )
  SELECT pg_catalog.jsonb_build_object(
    'all', (SELECT pg_catalog.jsonb_build_object(
              'total', pg_catalog.count(*),
              'paid', pg_catalog.count(*) FILTER (WHERE status = 'paid'),
              'free', pg_catalog.count(*) FILTER (WHERE status = 'free'),
              'unpaid', pg_catalog.count(*) FILTER (WHERE status = 'unpaid'),
              'closed', pg_catalog.count(*) FILTER (WHERE status = 'closed'),
              'active', pg_catalog.count(*) FILTER (WHERE is_active),
              'signed_up_7d', pg_catalog.count(*) FILTER (WHERE created_at > pg_catalog.now() - interval '7 days'),
              'signed_up_30d', pg_catalog.count(*) FILTER (WHERE created_at > pg_catalog.now() - interval '30 days')) FROM b),
    'by_type', (SELECT pg_catalog.jsonb_object_agg(business_type, c) FROM per))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_business_counts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_business_counts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_business_counts() TO authenticated;

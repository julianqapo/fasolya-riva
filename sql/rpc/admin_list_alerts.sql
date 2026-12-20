-- admin_list_alerts(p_show text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's alerts page and its bell (owner, 2026-12-20: "notification on the app as well"): each problem
--            the alert job found (admin_alert, 0385), with how often, when, whether its email and push went, and whether an
--            admin opened it. The newest problem first, 20 at a time, counted in the database (TABLE READ RULE).
--            Example: the bell shows 2; the page lists "Riva's shop PC silent since 21:10" and "no backup in 26 hours".
-- INPUTS:    p_show    'all' | 'unseen' (no admin opened it yet)
--            p_offset  the rows the screen already has (0 to 100,000)
-- OUTPUT:    {"rows": [20 rows: id, kind, id_business, business_name, ref, times, first_at, last_at, email_sent_at,
--            push_sent_at, seen_at], "total": how many match, "unseen": how many of all no admin opened}
-- TABLES:    admin_alert, business (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); a known show, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_list_alerts(p_show text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  IF p_show IS NULL OR p_show NOT IN ('all', 'unseen') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known show and an offset of 0 to 100,000', NULL, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'kind', r.kind, 'id_business', r.id_business,
               'business_name', r.business_name, 'ref', r.ref, 'times', r.times, 'first_at', r.first_at, 'last_at', r.last_at,
               'email_sent_at', r.email_sent_at, 'push_sent_at', r.push_sent_at, 'seen_at', r.seen_at) ORDER BY r.last_at DESC, r.id DESC)
             FROM (SELECT a.*, b.name::text AS business_name FROM public.admin_alert a LEFT JOIN public.business b ON b.id = a.id_business
                    WHERE p_show = 'all' OR a.seen_at IS NULL
                    ORDER BY a.last_at DESC, a.id DESC OFFSET p_offset LIMIT 20) r), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM public.admin_alert a WHERE p_show = 'all' OR a.seen_at IS NULL),
    'unseen', (SELECT pg_catalog.count(*) FROM public.admin_alert a WHERE a.seen_at IS NULL));
END
$$;
ALTER FUNCTION public.admin_list_alerts(text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_alerts(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_alerts(text, integer) TO authenticated;

-- admin_list_errors(p_period text, p_severity text, p_search text, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's error table (owner, 2026-12-20): the developer's log (system_error_log, both servers' rows that
--            reached the cloud), one row per error code at one business, with how often and when, so a bug that fails 500
--            times reads as one line. Sorted, filtered, counted and paged in the database (TABLE READ RULE).
--            Example: INVALID_VALUE at Riva, 500 times in the last hour; the admin opens it (admin_error_rows) and sees the inputs.
-- INPUTS:    p_period      '24h' | '7d' | '30d': rows written in that time
--            p_severity    'all' | 'critical' | 'warning': only rows of that severity are counted ('all': info too)
--            p_search      matches anywhere in the error code, the business's name or its link name (at most 100 characters)
--            p_sort        'last_at' | 'times' | 'error_code' | 'business' (its name); then the code and the business
--            p_descending  the direction; empty values always last
--            p_offset      the rows the screen already has (0 to 100,000)
-- OUTPUT:    {"rows": [50 rows: error_code, id_business (NULL for an error of no business), business_name, organization_slug,
--            severity (the worst of the group), times, first_at, last_at, last_message (the newest row's)],
--            "total": how many groups match, "critical": how many groups of the period have a critical row (search and
--            severity aside)}
-- TABLES:    system_error_log, business (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); a known period, severity and sort, a direction, a search of at most 100
--            characters, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. Developer data (DEVELOPER ONLY):
--            Fasolya's own team, never a business login.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_list_errors(p_period text, p_severity text, p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pat text; v_since timestamptz; v_out jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF p_period IS NULL OR p_period NOT IN ('24h', '7d', '30d') OR p_severity IS NULL OR p_severity NOT IN ('all', 'critical', 'warning')
     OR p_sort IS NULL OR p_sort NOT IN ('last_at', 'times', 'error_code', 'business') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known period, severity and sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  v_since := pg_catalog.now() - CASE p_period WHEN '24h' THEN interval '24 hours' WHEN '7d' THEN interval '7 days' ELSE interval '30 days' END;
  -- the typed text matches anywhere; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH g AS (   -- one group per code at one business, of the rows of the chosen severity
    SELECT e.error_code::text AS error_code, NULLIF(e.id_business, 0) AS id_business, b.name::text AS business_name,
           b.organization_slug::text AS organization_slug, pg_catalog.max(e.severity)::text AS severity,
           pg_catalog.count(*) AS times, pg_catalog.min(e.created_at) AS first_at, pg_catalog.max(e.created_at) AS last_at,
           (pg_catalog.array_agg(e.error_message ORDER BY e.created_at DESC, e.id DESC))[1] AS last_message
      FROM public.system_error_log e
      LEFT JOIN public.business b ON b.id = e.id_business
     WHERE e.created_at >= v_since AND (p_severity = 'all' OR e.severity::text = p_severity)
     GROUP BY e.error_code, e.id_business, b.name, b.organization_slug
  ), shown AS (
    SELECT * FROM g WHERE v_pat IS NULL OR g.error_code ILIKE v_pat OR g.business_name ILIKE v_pat OR g.organization_slug ILIKE v_pat
  ), ranked AS (   -- the chosen column, then the code and the business, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'last_at' THEN shown.last_at END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'last_at' THEN shown.last_at END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'times' THEN shown.times END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'times' THEN shown.times END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'error_code' THEN pg_catalog.lower(shown.error_code)
                                                         WHEN 'business' THEN pg_catalog.lower(shown.business_name) END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'error_code' THEN pg_catalog.lower(shown.error_code)
                                                     WHEN 'business' THEN pg_catalog.lower(shown.business_name) END END DESC NULLS LAST,
             shown.error_code, shown.id_business NULLS FIRST) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) - 'n' ORDER BY r.n) FROM ranked r
                       WHERE r.n > p_offset AND r.n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'critical', (SELECT pg_catalog.count(DISTINCT (e.error_code, e.id_business)) FROM public.system_error_log e
                  WHERE e.created_at >= v_since AND e.severity = 'critical'))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_list_errors(text, text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_errors(text, text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_errors(text, text, text, text, boolean, integer) TO authenticated;

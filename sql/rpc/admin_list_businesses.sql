-- admin_list_businesses(p_type text, p_status text, p_search text, p_sort text, p_descending boolean, p_offset integer)
--   RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's table of businesses (owner, 2026-12-20: subscribers, signed up, actively working, by type),
--            sorted, filtered, counted and paged in the database (TABLE READ RULE). Each row comes from fn_admin_businesses.
-- INPUTS:    p_type        NULL for every type, or a business_type.name
--            p_status      'all' | 'paid' | 'free' | 'unpaid' | 'closed' | 'active' | 'inactive' (not closed, no saved
--                          change in 7 days)
--            p_search      matches anywhere in the name, the link name or the owner's email (at most 100 characters)
--            p_sort        'name' | 'created_at' | 'subscribed_until' | 'last_activity_at'; then id
--            p_descending  the direction; empty values always last
--            p_offset      the rows the screen already has (0 to 100,000)
-- OUTPUT:    {"rows": [20 rows: id, name, organization_slug, email, business_type, sync_type, created_at, closed_at,
--            subscribed_until, status, is_active, last_activity_at, server_version, server_version_at, last_synced_at],
--            "total": how many match}
-- TABLES:    through fn_admin_businesses (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); a known type, status and sort, a direction, a search of at most 100
--            characters, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_list_businesses(p_type text, p_status text, p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pat text; v_out jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF (p_type IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.business_type WHERE name = p_type))
     OR p_status IS NULL OR p_status NOT IN ('all', 'paid', 'free', 'unpaid', 'closed', 'active', 'inactive')
     OR p_sort IS NULL OR p_sort NOT IN ('name', 'created_at', 'subscribed_until', 'last_activity_at') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known type, status and sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the typed text matches anywhere; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH shown AS (
    SELECT * FROM public.fn_admin_businesses() b
     WHERE (p_type IS NULL OR b.business_type = p_type)
       AND CASE p_status WHEN 'all' THEN true
                         WHEN 'active' THEN b.is_active
                         WHEN 'inactive' THEN b.closed_at IS NULL AND NOT COALESCE(b.is_active, false)
                         ELSE b.status = p_status END
       AND (v_pat IS NULL OR b.name ILIKE v_pat OR b.organization_slug ILIKE v_pat OR b.email ILIKE v_pat)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'created_at' THEN shown.created_at WHEN 'subscribed_until' THEN shown.subscribed_until
                                                         WHEN 'last_activity_at' THEN shown.last_activity_at END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'created_at' THEN shown.created_at WHEN 'subscribed_until' THEN shown.subscribed_until
                                                     WHEN 'last_activity_at' THEN shown.last_activity_at END END DESC NULLS LAST,
             shown.id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) - 'n' ORDER BY r.n) FROM ranked r
                       WHERE r.n > p_offset AND r.n <= p_offset + 20), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) TO authenticated;

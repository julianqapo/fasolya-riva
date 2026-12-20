-- 0381_admin_business_list
--
-- RUNS ON: cloud
-- WHAT:    fn_admin_businesses (one definition of each business's status and activity), admin_list_businesses (the admin
--          app's table: by type and status, searched, sorted and paged in the database, TABLE READ RULE) and
--          admin_business_counts (its overview, the same numbers per type).
-- WHY:     Owner, 2026-12-20: see the subscribers, the sign-ups and the businesses actively working, by type.
-- SAFE:    New read-only functions.
-- MATCHES: sql/rpc/fn_admin_businesses.sql, sql/rpc/admin_list_businesses.sql, sql/rpc/admin_business_counts.sql
-- TESTS:   sql_test/attack/120_admin_business_list.sql

-- sql/rpc/fn_admin_businesses.sql
CREATE FUNCTION public.fn_admin_businesses()
RETURNS TABLE (id bigint, name text, organization_slug text, email text, business_type text, sync_type text,
               created_at timestamptz, closed_at timestamptz, subscribed_until timestamptz, status text, is_active boolean,
               last_activity_at timestamptz, server_version text, server_version_at timestamptz, last_synced_at timestamptz)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT b.id, b.name::text, b.organization_slug::text, b.email::text, t.name::text, b.sync_type::text, b.created_at, b.closed_at,
         b.subscribed_until,
         CASE WHEN b.closed_at IS NOT NULL THEN 'closed'
              WHEN b.subscribed_until IS NULL OR b.subscribed_until <= pg_catalog.now() THEN 'unpaid'
              WHEN EXISTS (SELECT 1 FROM public.business_subscription s
                            WHERE s.id_business = b.id AND s.payment_ref IS NULL AND s.reversed_at IS NULL
                              AND s.starts_at <= pg_catalog.now() AND s.expire_at > pg_catalog.now()) THEN 'free'
              ELSE 'paid' END,
         b.closed_at IS NULL AND COALESCE(a.at > pg_catalog.now() - interval '7 days', false),   -- no Log row at all: not active
         a.at, y.server_version::text, y.server_version_at, y.last_synced_at
    FROM public.business b
    JOIN public.business_type t ON t.id = b.id_business_type
    LEFT JOIN public.business_sync y ON y.id_business = b.id
    LEFT JOIN LATERAL (SELECT pg_catalog.max(l.created_at) AS at FROM public.log l WHERE l.id_business = b.id) a ON true
$$;
ALTER FUNCTION public.fn_admin_businesses() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_businesses() FROM PUBLIC;

-- sql/rpc/admin_list_businesses.sql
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
                       WHERE r.n > p_offset AND r.n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_businesses(text, text, text, text, boolean, integer) TO authenticated;

-- sql/rpc/admin_business_counts.sql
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

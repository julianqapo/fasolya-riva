-- 0390_admin_lists_twenty
--
-- RUNS ON: cloud
-- WHAT:    The admin app's tables read 20 rows a page, no longer 50: admin_list_businesses, admin_list_shop_pcs,
--          admin_list_errors, admin_list_alerts and admin_list_actions answer 20 rows after p_offset. Nothing else changes:
--          the same inputs, the same order, the same totals.
-- WHY:     Owner, 2026-12-20: "load latest 20 at a time". The admin app is only read by Fasolya's team, newest first, and a
--          smaller page answers sooner. Example: Errors over 30 days builds and sends 20 groups, not 50, before the first
--          row shows.
-- SAFE:    The functions only, with the same inputs and the same output shape; the app joins pages by the rows it holds
--          (joinPage), so a page of 20 needs no app change.
-- MATCHES: sql/rpc/admin_list_businesses.sql, sql/rpc/admin_list_shop_pcs.sql, sql/rpc/admin_list_errors.sql,
--          sql/rpc/admin_list_alerts.sql, sql/rpc/admin_list_actions.sql
-- TESTS:   sql_test/attack/123_admin_readouts.sql (S08, P01)

-- sql/rpc/admin_list_businesses.sql
CREATE OR REPLACE FUNCTION public.admin_list_businesses(p_type text, p_status text, p_search text, p_sort text, p_descending boolean, p_offset integer)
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

-- sql/rpc/admin_list_shop_pcs.sql
CREATE OR REPLACE FUNCTION public.admin_list_shop_pcs(p_show text, p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_pat text; v_out jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF p_show IS NULL OR p_show NOT IN ('all', 'problem', 'waiting')
     OR p_sort IS NULL OR p_sort NOT IN ('name', 'pc_seen_at', 'unsent', 'server_version', 'errors_24h') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known show and sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the typed text matches anywhere; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH pcs AS (
    SELECT b.id, b.name::text AS name, b.organization_slug::text AS organization_slug, t.name::text AS business_type,
           b.sync_type::text AS sync_type, y.switch_requested_to::text AS switch_requested_to, y.id_local_server IS NOT NULL AS has_server,
           CASE WHEN y.id_local_server IS NOT NULL THEN y.server_approved_at END AS approved_at,
           y.server_version::text AS server_version, y.server_version_at, h.pc_seen_at, h.unsent, y.last_synced_at, h.sync_problem,
           CASE WHEN y.pending_local_server IS NOT NULL THEN y.pending_requested_at END AS waiting_since,
           (SELECT pg_catalog.count(*) FROM public.system_error_log e
             WHERE e.id_business = b.id AND e.severity IN ('warning', 'critical') AND e.created_at > pg_catalog.now() - interval '24 hours') AS errors_24h
      FROM public.business b
      JOIN public.business_type t ON t.id = b.id_business_type
      JOIN public.business_sync y ON y.id_business = b.id
      CROSS JOIN LATERAL public.fn_shop_pc_health(b.id) h
     WHERE b.closed_at IS NULL AND (y.id_local_server IS NOT NULL OR y.pending_local_server IS NOT NULL)
  ), shown AS (
    SELECT * FROM pcs
     WHERE CASE p_show WHEN 'problem' THEN pcs.sync_problem IS NOT NULL WHEN 'waiting' THEN pcs.waiting_since IS NOT NULL ELSE true END
       AND (v_pat IS NULL OR pcs.name ILIKE v_pat OR pcs.organization_slug ILIKE v_pat)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN pg_catalog.lower(shown.name) END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'pc_seen_at' THEN shown.pc_seen_at END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'pc_seen_at' THEN shown.pc_seen_at END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'unsent' THEN shown.unsent WHEN 'errors_24h' THEN shown.errors_24h END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'unsent' THEN shown.unsent WHEN 'errors_24h' THEN shown.errors_24h END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'server_version' THEN pg_catalog.string_to_array(shown.server_version, '.')::integer[] END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'server_version' THEN pg_catalog.string_to_array(shown.server_version, '.')::integer[] END DESC NULLS LAST,
             shown.id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.to_jsonb(r) - 'n' ORDER BY r.n) FROM ranked r
                       WHERE r.n > p_offset AND r.n <= p_offset + 20), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'problems', (SELECT pg_catalog.count(*) FROM pcs WHERE pcs.sync_problem IS NOT NULL),
    'waiting', (SELECT pg_catalog.count(*) FROM pcs WHERE pcs.waiting_since IS NOT NULL))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_shop_pcs(text, text, text, boolean, integer) TO authenticated;

-- sql/rpc/admin_list_errors.sql
CREATE OR REPLACE FUNCTION public.admin_list_errors(p_period text, p_severity text, p_search text, p_sort text, p_descending boolean, p_offset integer)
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
                       WHERE r.n > p_offset AND r.n <= p_offset + 20), '[]'::jsonb),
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

-- sql/rpc/admin_list_alerts.sql
CREATE OR REPLACE FUNCTION public.admin_list_alerts(p_show text, p_offset integer)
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

-- sql/rpc/admin_list_actions.sql
CREATE OR REPLACE FUNCTION public.admin_list_actions(p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 100,000', NULL, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'created_at', r.created_at,
               'admin_email', r.admin_email, 'action', r.action, 'id_business', r.id_business, 'business_name', r.business_name,
               'reason', r.reason, 'details', r.details) ORDER BY r.created_at DESC, r.id DESC)
             FROM (SELECT a.*, u.email AS admin_email, b.name::text AS business_name
                     FROM public.admin_action a JOIN public.admin_user u ON u.id = a.id_admin_user
                     LEFT JOIN public.business b ON b.id = a.id_business
                    ORDER BY a.created_at DESC, a.id DESC OFFSET p_offset LIMIT 20) r), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM public.admin_action));
END
$$;
ALTER FUNCTION public.admin_list_actions(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_actions(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_actions(integer) TO authenticated;

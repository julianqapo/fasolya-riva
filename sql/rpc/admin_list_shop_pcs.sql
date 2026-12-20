-- admin_list_shop_pcs(p_show text, p_search text, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's shop PC health table (owner, 2026-12-20): every open business with a shop PC, or a PC waiting
--            for its owner's approval, with what its PC runs and how it is doing, so Fasolya's team sees a silent or stuck
--            shop, or an old version, before the owner calls. How the PC is doing is fn_shop_pc_health, exactly what the
--            owner's own Shop PC card says (get_local_server_status). Sorted, filtered, counted and paged in the database
--            (TABLE READ RULE).
--            Example: Riva's shop PC has not reached the cloud since 21:10 (OUT_OF_TOUCH); the admin filters "problem",
--            sees it first, and calls her before her cloud copy is a day old.
-- INPUTS:    p_show        'all' | 'problem' (OUT_OF_TOUCH, STUCK or SWITCH_REFUSED) | 'waiting' (a PC waits for approval)
--            p_search      matches anywhere in the name or the link name (at most 100 characters)
--            p_sort        'name' | 'pc_seen_at' | 'unsent' | 'server_version' (by its numbers: 1.10.0 after 1.9.0) |
--                          'errors_24h'; then id
--            p_descending  the direction; empty values always last
--            p_offset      the rows the screen already has (0 to 100,000)
-- OUTPUT:    {"rows": [50 rows: id, name, organization_slug, business_type, sync_type, switch_requested_to, has_server,
--            approved_at, server_version, server_version_at, pc_seen_at, unsent, last_synced_at, sync_problem,
--            waiting_since, errors_24h (the business's warning and critical rows in system_error_log, last 24 hours)],
--            "total": how many match, "problems": how many of all have a problem, "waiting": how many of all wait}
-- TABLES:    business, business_type, business_sync, system_error_log (read); fn_shop_pc_health
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); a known show and sort, a direction, a search of at most 100 characters, an
--            offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, INVALID_VALUE

CREATE FUNCTION public.admin_list_shop_pcs(p_show text, p_search text, p_sort text, p_descending boolean, p_offset integer)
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
                       WHERE r.n > p_offset AND r.n <= p_offset + 50), '[]'::jsonb),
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

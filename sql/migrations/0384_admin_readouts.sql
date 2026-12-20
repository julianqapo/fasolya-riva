-- 0384_admin_readouts
--
-- RUNS ON: cloud
-- WHAT:    The admin app's remaining readouts: admin_business_detail (one business: its months with which can be taken back,
--          the plans, what admins did to it), admin_list_errors and admin_error_rows (the developer's log grouped by code
--          and business, and one group's newest rows), admin_list_actions (what every admin did), admin_list_alerts (the
--          alerts and the bell's count) and admin_mark_alerts_seen (an admin opened them).
-- WHY:     Owner, 2026-12-20: the admin app monitors everything: subscriptions, errors, alerts, and who did what.
-- SAFE:    New functions only; nothing saved changes.
-- MATCHES: sql/rpc/admin_business_detail.sql, sql/rpc/admin_list_errors.sql, sql/rpc/admin_error_rows.sql,
--          sql/rpc/admin_list_actions.sql, sql/rpc/admin_list_alerts.sql, sql/rpc/admin_mark_alerts_seen.sql
-- TESTS:   sql_test/attack/123_admin_readouts.sql (the alerts with the job that makes them: 124_admin_alerts.sql)

-- sql/rpc/admin_business_detail.sql
CREATE FUNCTION public.admin_business_detail(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_business jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  SELECT pg_catalog.to_jsonb(b) - 'server_version' - 'server_version_at' - 'last_synced_at' INTO v_business
    FROM public.fn_admin_businesses() b WHERE b.id = p_id_business;
  IF v_business IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such business', 'business', p_id_business);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'business', v_business,
    'months', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', s.id, 'plan_name', p.name, 'price', s.fee,
                 'currency', s.currency_code, 'starts_at', s.starts_at, 'expire_at', s.expire_at,
                 'source', CASE WHEN s.payment_ref IS NULL THEN 'free' WHEN s.payment_ref LIKE 'admin:%' THEN 'admin' ELSE 'online' END,
                 'reversed_at', s.reversed_at,
                 -- admin_reverse_month's own checks, in the same words
                 'can_reverse', COALESCE(s.payment_ref LIKE 'admin:%', false) AND s.reversed_at IS NULL AND v_business ->> 'closed_at' IS NULL
                   AND NOT EXISTS (SELECT 1 FROM public.business_subscription l WHERE l.id_business = s.id_business
                                     AND l.reversed_at IS NULL AND l.expire_at > s.expire_at))
                 ORDER BY s.starts_at DESC, s.id DESC)
               FROM public.business_subscription s JOIN public.subscription_plan p ON p.id = s.id_subscription_plan
              WHERE s.id_business = p_id_business), '[]'::jsonb),
    'plans', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'name', p.name, 'price', p.fee,
                 'currency', p.currency_code) ORDER BY p.is_default DESC, p.fee, p.id) FROM public.subscription_plan p), '[]'::jsonb),
    'actions', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'created_at', a.created_at,
                 'admin_email', a.admin_email, 'action', a.action, 'reason', a.reason, 'details', a.details) ORDER BY a.created_at DESC, a.id DESC)
               FROM (SELECT x.*, u.email AS admin_email FROM public.admin_action x JOIN public.admin_user u ON u.id = x.id_admin_user
                      WHERE x.id_business = p_id_business ORDER BY x.created_at DESC, x.id DESC LIMIT 50) a), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.admin_business_detail(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_business_detail(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_business_detail(bigint) TO authenticated;

-- sql/rpc/admin_list_errors.sql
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

-- sql/rpc/admin_error_rows.sql
CREATE FUNCTION public.admin_error_rows(p_error_code text, p_id_business bigint, p_period text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_admin_login(false);
  IF pg_catalog.char_length(COALESCE(p_error_code, '')) NOT BETWEEN 1 AND 50 OR p_period IS NULL OR p_period NOT IN ('24h', '7d', '30d') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an error code of 1 to 50 characters and a known period', NULL, NULL);
  END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'created_at', e.created_at, 'severity', e.severity,
            'origin', e.origin, 'message', e.error_message, 'details', e.error_details, 'table_name', e.table_name, 'row_id', e.record_id)
            ORDER BY e.created_at DESC, e.id DESC)
    FROM (SELECT * FROM public.system_error_log x
           WHERE x.error_code = p_error_code AND x.id_business = COALESCE(p_id_business, 0)
             AND x.created_at >= pg_catalog.now() - CASE p_period WHEN '24h' THEN interval '24 hours' WHEN '7d' THEN interval '7 days' ELSE interval '30 days' END
           ORDER BY x.created_at DESC, x.id DESC LIMIT 20) e), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_error_rows(text, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_error_rows(text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_error_rows(text, bigint, text) TO authenticated;

-- sql/rpc/admin_list_actions.sql
CREATE FUNCTION public.admin_list_actions(p_offset integer)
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
                    ORDER BY a.created_at DESC, a.id DESC OFFSET p_offset LIMIT 50) r), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM public.admin_action));
END
$$;
ALTER FUNCTION public.admin_list_actions(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_actions(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_actions(integer) TO authenticated;

-- sql/rpc/admin_list_alerts.sql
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
                    ORDER BY a.last_at DESC, a.id DESC OFFSET p_offset LIMIT 50) r), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM public.admin_alert a WHERE p_show = 'all' OR a.seen_at IS NULL),
    'unseen', (SELECT pg_catalog.count(*) FROM public.admin_alert a WHERE a.seen_at IS NULL));
END
$$;
ALTER FUNCTION public.admin_list_alerts(text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_alerts(text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_alerts(text, integer) TO authenticated;

-- sql/rpc/admin_mark_alerts_seen.sql
CREATE FUNCTION public.admin_mark_alerts_seen(p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  PERFORM public.fn_admin_login(false);
  IF COALESCE(pg_catalog.cardinality(p_ids), 0) NOT BETWEEN 1 AND 500 OR pg_catalog.array_position(p_ids, NULL) IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', '1 to 500 alerts, none empty', 'admin_alert', NULL);
  END IF;
  UPDATE public.admin_alert SET seen_at = pg_catalog.now() WHERE id = ANY (p_ids) AND seen_at IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('seen', v_n);
END
$$;
ALTER FUNCTION public.admin_mark_alerts_seen(bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_mark_alerts_seen(bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_mark_alerts_seen(bigint[]) TO authenticated;

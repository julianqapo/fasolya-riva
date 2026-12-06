-- next_system_errors(p_id_business bigint, p_limit integer) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYSTEM ERROR LOG SYNC RULE: the shop PC's log worker reads the business's error rows this PC wrote and the
--            cloud does not have yet (origin 'local', is_synced false), oldest first by counter, up to p_limit (at most 200),
--            in the shape push_system_errors takes. Rows of no business (id_business 0) stay here: the cloud takes only the
--            business's own.
-- INPUTS:    the business (the shop PC's own); how many rows at most
-- OUTPUT:    [{id, counter, table_name, record_id, id_staff, id_customer, error_source, error_code, error_message,
--            error_details, severity, created_at}]
-- TABLES:    system_error_log (read)
-- LOCKS:     none: it reads; a row is marked sent only after the cloud confirms it (mark_system_errors_synced), and sending
--            one twice is harmless (push_system_errors: ON CONFLICT DO NOTHING)
-- CHECKS:    a limit from 1 to 200 (INVALID_VALUE)
-- CALLED BY: the local server's log worker (shop-pc/server/src/cloud/logs.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.next_system_errors(p_id_business bigint, p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'from 1 to 200 rows', 'system_error_log', NULL);
  END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', e.id, 'counter', e.counter, 'table_name', e.table_name,
      'record_id', e.record_id, 'id_staff', e.id_staff, 'id_customer', e.id_customer, 'error_source', e.error_source,
      'error_code', e.error_code, 'error_message', e.error_message, 'error_details', e.error_details, 'severity', e.severity,
      'created_at', e.created_at) ORDER BY e.counter)
    FROM (SELECT * FROM public.system_error_log WHERE id_business = p_id_business AND origin = 'local' AND NOT is_synced
           ORDER BY counter LIMIT p_limit) e), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.next_system_errors(bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.next_system_errors(bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.next_system_errors(bigint, integer) TO fasolya_local_server;

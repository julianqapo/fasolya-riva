-- push_system_errors(p_rows jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYSTEM ERROR LOG SYNC RULE: the active local server pushes its own error rows (origin 'local'), in counter order, 200 at a
--            time, on their own path (never sync_queue). A repeated push is harmless. Returns the ids now on the cloud, so the
--            local worker marks exactly those synced.
-- INPUTS:    [{id, counter, table_name, record_id, id_staff, id_customer, error_source, error_code, error_message, error_details, severity, created_at}]
-- OUTPUT:    {"accepted": [ids]}
-- TABLES:    system_error_log (insert)
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the active local server (NO_PERMISSION, SERVER_REPLACED); origin and business are forced from the login
-- CALLED BY: the local server's log worker
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.push_system_errors(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  INSERT INTO public.system_error_log (origin, id_business, id, table_name, record_id, id_staff, id_customer, error_source, error_code,
    error_message, error_details, severity, created_at, is_synced, counter)
  SELECT 'local', v_biz, (x ->> 'id')::bigint, x ->> 'table_name', (x ->> 'record_id')::bigint, (x ->> 'id_staff')::bigint,
         (x ->> 'id_customer')::uuid, (x ->> 'error_source')::public.error_source, x ->> 'error_code', x ->> 'error_message',
         COALESCE(x -> 'error_details', '{}'), (x ->> 'severity')::public.error_severity, COALESCE((x ->> 'created_at')::timestamptz, pg_catalog.now()),
         true, (x ->> 'counter')::bigint
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x
  ON CONFLICT (origin, id_business, id) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('accepted', (SELECT pg_catalog.jsonb_agg(x -> 'id') FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x));
END
$$;
ALTER FUNCTION public.push_system_errors(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_system_errors(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.push_system_errors(jsonb) TO authenticated;

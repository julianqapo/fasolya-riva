-- push_system_errors(p_rows jsonb) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYSTEM ERROR LOG SYNC RULE: the active local server pushes its own error rows (origin 'local'), in counter order, 200 at a
--            time, on their own path (never sync_queue). A repeated push is harmless. Returns the ids now on the cloud, so the
--            local worker marks exactly those synced.
--            THE NUMBERS CARRY ON: a new or emptied shop PC numbers its errors from 1, and the cloud already holds the PC
--            before it under those numbers. Then nothing is saved and "last" says the highest numbers held here; the PC
--            numbers its rows after them (carry_on_system_errors) and sends again. Why: the new rows were skipped as "already
--            here" and answered as saved, so Riva's new PC warned that its certificate was not renewed and nobody ever saw it.
-- INPUTS:    [{id, counter, table_name, record_id, id_staff, id_customer, error_source, error_code, error_message, error_details, severity, created_at}]
-- OUTPUT:    {"accepted": [ids]}; when a number is already another row's: {"accepted": [ids of the rows really here],
--            "last": {"id", "counter"}}
-- TABLES:    system_error_log (read, insert). received_at is never taken from the PC: the column's default gives the cloud's
--            moment of arrival (0387), so a row sent a day late is still alerted (fn_admin_find_alerts), and a PC that sends a
--            received_at of its own changes nothing.
-- LOCKS:     the business lock (fn_server_login)
-- CHECKS:    the active local server (NO_PERMISSION, SERVER_REPLACED); origin and business are forced from the login; the same
--            row sent again = the same id, counter, code and moment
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
DECLARE
  v_biz  bigint := public.fn_server_login();
  v_same jsonb;      -- the rows sent before, whose answer was lost: really here
  v_clash boolean;   -- a number here belongs to another row: this PC started from 1 after another one
BEGIN
  SELECT pg_catalog.jsonb_agg(m.id ORDER BY m.id) FILTER (WHERE m.same), COALESCE(pg_catalog.bool_or(NOT m.same), false) INTO v_same, v_clash
    FROM (SELECT (x ->> 'id')::bigint AS id,
                 e.id = (x ->> 'id')::bigint AND e.counter = (x ->> 'counter')::bigint AND e.error_code = (x ->> 'error_code')
                   AND e.created_at = COALESCE((x ->> 'created_at')::timestamptz, e.created_at) AS same
            FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x
            JOIN public.system_error_log e ON e.origin = 'local' AND e.id_business = v_biz
             AND (e.id = (x ->> 'id')::bigint OR e.counter = (x ->> 'counter')::bigint)) m;
  IF v_clash THEN
    RETURN (SELECT pg_catalog.jsonb_build_object('accepted', COALESCE(v_same, '[]'),
                     'last', pg_catalog.jsonb_build_object('id', pg_catalog.max(e.id), 'counter', pg_catalog.max(e.counter)))
              FROM public.system_error_log e WHERE e.origin = 'local' AND e.id_business = v_biz);
  END IF;
  INSERT INTO public.system_error_log (origin, id_business, id, table_name, record_id, id_staff, id_customer, error_source, error_code,
    error_message, error_details, severity, created_at, is_synced, counter)
  SELECT 'local', v_biz, (x ->> 'id')::bigint, x ->> 'table_name', (x ->> 'record_id')::bigint, (x ->> 'id_staff')::bigint,
         (x ->> 'id_customer')::uuid, (x ->> 'error_source')::public.error_source, x ->> 'error_code', x ->> 'error_message',
         COALESCE(x -> 'error_details', '{}'), (x ->> 'severity')::public.error_severity, COALESCE((x ->> 'created_at')::timestamptz, pg_catalog.now()),
         true, (x ->> 'counter')::bigint
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x
  ON CONFLICT DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('accepted', (SELECT pg_catalog.jsonb_agg(x -> 'id') FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) x));
END
$$;
ALTER FUNCTION public.push_system_errors(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_system_errors(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.push_system_errors(jsonb) TO authenticated;

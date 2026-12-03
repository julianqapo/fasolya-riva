-- 0202_push_system_errors_clash
--
-- RUNS ON: cloud
-- WHAT:    push_system_errors no longer skips a shop PC's error row whose number another row already has: it saves nothing and
--          answers the highest numbers it holds ("last"), so the PC numbers its rows after them (0203) and sends again. The
--          same row sent twice stays harmless.
-- WHY:     A new or emptied shop PC numbers its errors from 1; the cloud took them for the old PC's rows and answered "saved".
--          Example: Riva's new PC warned that its certificate was not renewed, as error 1; the cloud kept the old PC's error 1,
--          and the developer never saw the warning.
-- SAFE:    A function body only; "accepted" keeps its meaning, so a shop PC on the version before only keeps its rows waiting.
-- MATCHES: sql/rpc/push_system_errors.sql; sql/RULES.md SYSTEM ERROR LOG SYNC RULE
CREATE OR REPLACE FUNCTION public.push_system_errors(p_rows jsonb)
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

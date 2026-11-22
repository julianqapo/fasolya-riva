-- 0028_mark_lines_printed_cloud
--
-- RUNS ON: cloud
-- WHAT:    mark_lines_printed_cloud, the printer server's way to mark lines printed in cloud mode.
-- WHY:     In cloud mode the local server is a login on the cloud and writes only through functions (RPC ONLY RULE).
-- MATCHES: sql/rpc/mark_lines_printed_cloud.sql

-- rpc/mark_lines_printed_cloud.sql
CREATE FUNCTION public.mark_lines_printed_cloud(p_ids bigint[])
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN public.mark_lines_printed(public.fn_server_login(), p_ids);
END
$$;
ALTER FUNCTION public.mark_lines_printed_cloud(bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_lines_printed_cloud(bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_lines_printed_cloud(bigint[]) TO authenticated;

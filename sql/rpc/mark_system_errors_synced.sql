-- mark_system_errors_synced(p_id_business bigint, p_ids bigint[]) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   SYSTEM ERROR LOG SYNC RULE: after the cloud confirmed them (push_system_errors' "accepted"), the log worker
--            marks exactly those error rows sent (is_synced true), so they are not sent again.
-- INPUTS:    the business (the shop PC's own); the ids the cloud accepted
-- OUTPUT:    how many rows were marked
-- TABLES:    system_error_log (update: is_synced)
-- LOCKS:     the rows it marks, by its UPDATE (marking twice changes nothing)
-- CHECKS:    only this business's rows written on this PC (another business's id, or a cloud row, is left as it is)
-- CALLED BY: the local server's log worker (shop-pc/server/src/cloud/logs.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.mark_system_errors_synced(p_id_business bigint, p_ids bigint[])
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  UPDATE public.system_error_log SET is_synced = true
   WHERE id_business = p_id_business AND origin = 'local' AND id = ANY (COALESCE(p_ids, '{}')) AND NOT is_synced;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.mark_system_errors_synced(bigint, bigint[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_system_errors_synced(bigint, bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_system_errors_synced(bigint, bigint[]) TO fasolya_local_server;

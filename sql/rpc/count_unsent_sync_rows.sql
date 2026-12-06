-- count_unsent_sync_rows(p_id_business bigint) RETURNS integer
--
-- RUNS ON:   local only
-- PURPOSE:   How many of the business's changes on this shop PC have not reached the cloud yet (sync_queue rows not
--            'completed'). The sync worker sends it to the cloud about every 30 seconds (report_local_server), so the owner's
--            Shop PC card shows "Waiting to send: 3" and warns when changes stop arriving.
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    the count
-- TABLES:    sync_queue (read)
-- LOCKS:     none (a count of a moment; the next report corrects it)
-- CHECKS:    none: it reads only
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.count_unsent_sync_rows(p_id_business bigint)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT pg_catalog.count(*)::integer FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed'
$$;
ALTER FUNCTION public.count_unsent_sync_rows(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.count_unsent_sync_rows(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.count_unsent_sync_rows(bigint) TO fasolya_local_server;

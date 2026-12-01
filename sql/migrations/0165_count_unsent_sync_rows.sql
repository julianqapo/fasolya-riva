-- 0165_count_unsent_sync_rows
--
-- RUNS ON: local
-- WHAT:    New count_unsent_sync_rows: how many of the business's changes on the shop PC have not reached the cloud.
-- WHY:     The shop PC tells the cloud how many changes wait on it (report_local_server, 0164), so the owner's Shop PC card
--          shows them and warns when they stop arriving; its program's role reads no table, so it needs this one count.
-- MATCHES: sql/rpc/count_unsent_sync_rows.sql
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

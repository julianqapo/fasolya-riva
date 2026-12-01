-- get_sync_position() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYNC POSITION RULE: tells the business's active local server how far the cloud got: the highest queue id the
--            cloud has applied (business_sync.last_applied_queue_id, saved with the rows by apply_sync_batch). The sync
--            worker reads it before every batch and at the daily check, and passes it to requeue_after_cloud_restore on the
--            local server, which sends again any completed row the cloud no longer has (after the cloud was restored to an
--            earlier time).
-- INPUTS:    none
--            It also says whether the owner asked to move back to the cloud (SYNC BARRIER step 1, 0171): the worker reads it
--            here, at most 30 seconds after the request, instead of waiting for its next token renewal (up to a day).
-- OUTPUT:    {"last_applied_queue_id": n (0 when nothing was applied yet: a new server, or a fresh switch to hybrid),
--            "sync_type", "switch_requested_to", "switch_requested_at", "pos_reset": null | {"hash", "requested_at"}: the
--            owner's new shop PC password waiting (OWNER PASSWORD FROM THE CLOUD RULE, 0173)}
-- TABLES:    business_sync (read)
-- LOCKS:     the business lock (fn_server_login), so it never reads in the middle of a push of this business
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED)
-- CALLED BY: the local server's sync worker
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. Reads only.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED

CREATE FUNCTION public.get_sync_position()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('last_applied_queue_id', COALESCE(s.last_applied_queue_id, 0),
    'sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz),
    'switch_requested_to', s.switch_requested_to, 'switch_requested_at', s.switch_requested_at,
    'pos_reset', CASE WHEN s.pos_reset_hash IS NOT NULL THEN pg_catalog.jsonb_build_object('hash', s.pos_reset_hash, 'requested_at', s.pos_reset_at) END);
END
$$;
ALTER FUNCTION public.get_sync_position() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_sync_position() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sync_position() TO authenticated;

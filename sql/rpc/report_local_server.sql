-- report_local_server(p_copied bigint, p_to_copy bigint, p_unsent integer) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The business's active shop PC tells the cloud how it is doing, so the owner's Shop PC card shows it too
--            (get_local_server_status): during its first copy of the business, the rows written of the rows to copy
--            (LOCAL START RULE; every few seconds, and once more when done); afterwards, how many of its changes still
--            wait to be sent (its sync worker, about every 30 seconds while it reaches the cloud); during the move back to the
--            cloud, the changes sent of those to send, in the copy fields (SYNC BARRIER, 0171). The time of the last
--            report is how the card knows the shop PC is still in touch.
-- INPUTS:    the rows copied and the rows to copy (both, or neither); the changes waiting (or none). At least one of the two.
-- OUTPUT:    {"ok": true}
-- TABLES:    business_sync (update: copy_rows, copy_total, copy_reported_at, unsent_count, unsent_reported_at), business (read)
-- LOCKS:     the business lock (fn_server_login), then the business_sync row by its UPDATE
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); the business is hybrid
--            (SYNC_NOT_HYBRID: a cloud-mode business has no shop PC copy or queue); the numbers whole and in range: rows
--            copied 0 to the rows to copy, waiting 0 or more (INVALID_VALUE; the table's business_sync_report_check holds
--            the same, DATABASE IS THE GATE)
-- CALLED BY: the local server program (shop-pc/server/src/lifecycle.ts during the copy, sync.ts after), with its device
--            or sync token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: it is
--            the PC's own state, not a change anyone made (P10 list, sql_test/attack/04_direct_writes_and_functions.sql).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, SYNC_NOT_HYBRID, INVALID_VALUE

CREATE FUNCTION public.report_local_server(p_copied bigint, p_to_copy bigint, p_unsent integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'only a hybrid business has a shop PC copy and queue', 'business', v_biz);
  END IF;
  IF (p_copied IS NULL) <> (p_to_copy IS NULL) OR (p_copied IS NULL AND p_unsent IS NULL)
     OR COALESCE(p_copied < 0 OR p_copied > p_to_copy, false) OR COALESCE(p_unsent < 0, false) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the rows copied of the rows to copy, and / or the changes waiting', 'business_sync', v_biz);
  END IF;
  UPDATE public.business_sync
     SET copy_rows          = CASE WHEN p_copied IS NULL THEN copy_rows ELSE p_copied END,
         copy_total         = CASE WHEN p_copied IS NULL THEN copy_total ELSE p_to_copy END,
         copy_reported_at   = CASE WHEN p_copied IS NULL THEN copy_reported_at ELSE pg_catalog.now() END,
         unsent_count       = COALESCE(p_unsent, unsent_count),
         unsent_reported_at = CASE WHEN p_unsent IS NULL THEN unsent_reported_at ELSE pg_catalog.now() END,
         updated_at         = pg_catalog.now()
   WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('ok', true);
END
$$;
ALTER FUNCTION public.report_local_server(bigint, bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.report_local_server(bigint, bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.report_local_server(bigint, bigint, integer) TO authenticated;

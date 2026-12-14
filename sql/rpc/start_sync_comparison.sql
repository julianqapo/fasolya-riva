-- start_sync_comparison(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC HEALTH RULE, daily check, step 1: is a comparison with the cloud due today, is nothing in flight, and what
--            to compare. Due once a day, after the business's midnight (fn_business_today later than last_compared_day),
--            so a PC that was off at midnight compares at its next chance (MISSED NIGHT RULE). Not due while the PC is
--            switched off or locked for the switch to cloud (the SYNC BARRIER compares then on its own), nor while the old Log
--            rows are still being copied (business_sync.is_log_download_done false; owner, 2026-12-14, 0331): the first
--            check comes once they are all here, usually minutes to hours after the PC started. Why: the check left the Log
--            out until then, and when the copy finished in the middle of a check, its end expected the Log its start had
--            left out and logged a false critical error. Example: Riva's new PC finishes its Log copy at 03:00:05, during the
--            03:00 check; the developer's log gets INVALID_VALUE for a comparison nothing was wrong with.
--            Nothing in flight: no change of the business waits in sync_queue ('pending' or 'in_progress'); the newest
--            queue id is noted, and finish_sync_comparison throws the result away if it changed.
--            What: every synced table (those with the SYNC LOCK GUARD) with its columns here, the Log included, and
--            product_img.local_path left out (a path on this PC's disk the cloud does not have).
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    {"due": false} or {"due": true, "quiet": bool, "queue_id": n (the newest, 0 when none), "tables": {name: [columns]}}
-- TABLES:    business_sync, sync_queue (read)
-- LOCKS:     none: a read; finish_sync_comparison checks again that nothing moved
-- CHECKS:    none: it reads
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role, at most once an hour
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.start_sync_comparison(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = p_id_business;
  IF NOT FOUND OR s.is_replaced OR s.is_lockdown_mode OR NOT s.is_log_download_done
     OR s.last_compared_day >= public.fn_business_today(p_id_business) THEN
    RETURN pg_catalog.jsonb_build_object('due', false);
  END IF;
  RETURN pg_catalog.jsonb_build_object('due', true,
    'quiet', NOT EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed'),
    'queue_id', COALESCE((SELECT pg_catalog.max(id) FROM public.sync_queue WHERE id_business = p_id_business), 0),
    'tables', public.fn_sync_compare_columns(true));
END
$$;
ALTER FUNCTION public.start_sync_comparison(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_sync_comparison(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_sync_comparison(bigint) TO fasolya_local_server;

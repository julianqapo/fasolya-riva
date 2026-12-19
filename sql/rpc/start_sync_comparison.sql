-- start_sync_comparison(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   SYNC HEALTH RULE, daily check, step 1: is a comparison with the cloud due today, is nothing in flight, and what
--            to compare. Due once a day, after the business's midnight (fn_business_today later than last_compared_day),
--            so a PC that was off at midnight compares at its next chance (MISSED NIGHT RULE). Not due while the PC is
--            switched off or locked for the switch to cloud (the SYNC BARRIER compares then on its own). While the old Log
--            rows are still being copied the check runs without the Log (0336; replaced 0331, which ran no check at all then:
--            a copy stuck for days, a PC that must be updated first, left the business with no daily check). A copy that
--            ends in the middle of a check is no error: finish_sync_comparison answers busy and the next hour compares the Log too.
--            Nothing in flight: no change of the business waits in sync_queue ('pending' or 'in_progress'); the newest
--            queue id is noted, and finish_sync_comparison throws the result away if it changed.
--            What: every synced table (those with the SYNC LOCK GUARD) with its columns here; the Log is left out until
--            its old rows are all copied (business_sync.is_log_download_done: it differs from the cloud on purpose until
--            then), and product_img.local_path always (a path on this PC's disk the cloud does not have).
-- INPUTS:    the business (the shop PC's own)
-- OUTPUT:    {"due": false} or {"due": true, "quiet": bool, "queue_id": n (the newest, 0 when none), "tables": {name: [columns]}}
-- TABLES:    business_sync, sync_queue (read)
-- LOCKS:     none: a read; finish_sync_comparison checks again that nothing moved
-- CHECKS:    none: it reads
-- CALLED BY: nothing since 2026-12-19 (owner; before, the shop PC's sync worker at most once an hour):
--            nothing is counted against the cloud, daily or before the move: an empty sync queue already says the cloud has
--            everything (sql/RULES.md: SYNC HEALTH RULE, SYNC BARRIER step 4). Kept because the schema only grows (CLAUDE.md
--            section 2, Database rules 1).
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
  IF NOT FOUND OR s.is_replaced OR s.is_lockdown_mode
     OR s.last_compared_day >= public.fn_business_today(p_id_business) THEN
    RETURN pg_catalog.jsonb_build_object('due', false);
  END IF;
  RETURN pg_catalog.jsonb_build_object('due', true,
    'quiet', NOT EXISTS (SELECT 1 FROM public.sync_queue WHERE id_business = p_id_business AND status <> 'completed'),
    'queue_id', COALESCE((SELECT pg_catalog.max(id) FROM public.sync_queue WHERE id_business = p_id_business), 0),
    'tables', public.fn_sync_compare_columns(s.is_log_download_done));
END
$$;
ALTER FUNCTION public.start_sync_comparison(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_sync_comparison(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_sync_comparison(bigint) TO fasolya_local_server;

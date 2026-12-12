-- 0285_cancel_move_to_cloud
--
-- RUNS ON: cloud
-- WHAT:    cancel_move_to_cloud: the owner takes back their request to move back to the cloud (business_sync.switch_requested_to
--          'cloud') before the shop PC finished it. The business stays on its shop PC, which stops the move within 30 seconds; a
--          lock already on comes off 5 minutes after the last change it was sending.
-- WHY:     A request could not be taken back. A move that cannot finish (a change the cloud keeps refusing, or the copies
--          found different) stayed asked for good: the owner's card said "Moving back to the cloud" and the shop PC's daily
--          comparison never ran again. Example: Riva asks to move back while her paid time has ended (business.subscribed_until
--          1 December); she decides to keep her shop PC, and nothing could take the request away.
-- SAFE:    A new function only. No table changes; no row is touched by the migration itself.
-- MATCHES: sql/rpc/cancel_move_to_cloud.sql; sql/RULES.md SYNC BARRIER
-- TESTS:   sql_test/attack/47_move_to_cloud.sql (M06), the guard lists in 00_permission_matrix.sql, 04_direct_writes_and_functions.sql
--          (P10), 11_input_list.sql and 19_staff_login.sql (S08)

-- rpc/cancel_move_to_cloud.sql
CREATE FUNCTION public.cancel_move_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no move back to the cloud is in progress', 'business_sync', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('switch_requested_to', NULL);
END
$$;
ALTER FUNCTION public.cancel_move_to_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_move_to_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_move_to_cloud() TO authenticated;

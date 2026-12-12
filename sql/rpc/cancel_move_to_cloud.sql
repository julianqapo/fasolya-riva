-- cancel_move_to_cloud() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SYNC BARRIER: the owner takes back their request to move back to the cloud (business_sync.switch_requested_to
--            'cloud', made by request_mode_switch) before the shop PC finished it. The business stays on its shop PC. The PC
--            reads it with its position (get_sync_position) within 30 seconds and stops the move: it locks no more for it,
--            and a lock already on comes off by its own 5 minutes after the last change it was sending (sync_barrier_progress). The cloud's last step
--            (switch_step 'finish_to_cloud') needs the request, so a move taken back first can never finish afterwards.
--            Why: a move that could not finish (a change the cloud keeps refusing, the copies found different) stayed asked
--            for good: the card said "Moving back to the cloud" and the daily comparison never ran again. Example: Riva asks
--            to move back on 1 December, her paid time has ended, and nothing could take the request away.
-- INPUTS:    none
-- OUTPUT:    {"switch_requested_to": null}
-- TABLES:    business_sync (update)
-- LOCKS:     the business lock (fn_staff_login), then the business_sync row in one compare-and-set UPDATE: a finish_to_cloud
--            at the same moment runs wholly before it (then this is refused) or after it (then that is refused)
-- CHECKS:    owner only (NO_PERMISSION); any owner login: taking back a request switches nothing off (OWNER REAUTH RULE,
--            listed in guard S08); a move back to the cloud asked for and not finished (INVALID_VALUE: moved already, or
--            nothing asked)
-- RECORD:    none: it runs only for a hybrid business, whose cloud Log is read only (SYNC LOCK GUARD), and it changes no row
--            of the business, only takes back the owner's own request (listed in guard P10)
-- CALLED BY: settings (owner): the Shop PC card's "Cancel the move", on the cloud address, pressable although it is view only
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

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

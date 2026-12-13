-- go_back_to_cloud() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   GO BACK TO CLOUD: while a switch to hybrid is still in progress, the owner keeps the cloud as the writer: the request and
--            the server id are cleared (the local server switches itself off at its next call, UNSENT CHANGES screen) and
--            sync_type is 'cloud' again. The app warns first that orders taken on the local server meanwhile must be entered again.
--            Rows the local server already pushed keep their ids, so every id counter of a synced table is moved past this
--            business's highest id first (fn_move_cloud_counters, 0142), or the cloud's next bill could get a number it has.
-- INPUTS:    see the signature
-- OUTPUT:    {...}
-- TABLES:    business_sync, business (update), log (insert); every synced table and its id counter (fn_move_cloud_counters)
-- LOCKS:     the business lock (fn_staff_login), then the rows; every synced table for a moment (fn_move_cloud_counters)
-- CHECKS:    owner only, from the owner's email login at any time (an email code, 0186; 0313: no longer the last 10 minutes)
--            (EMAIL_LOGIN_NEEDED, OWNER REAUTH RULE: a POS login is refused); a switch to hybrid in progress (INVALID_VALUE)
-- RECORD:    a Log row (0048)
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, EMAIL_LOGIN_NEEDED, INVALID_VALUE, SWITCH_BUSY (try again)

CREATE FUNCTION public.go_back_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  UPDATE public.business_sync SET switch_requested_to = NULL, id_local_server = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'hybrid';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no switch to hybrid is in progress', 'business_sync', l.o_id_business); END IF;
  PERFORM public.fn_move_cloud_counters(l.o_id_business);   -- rows already pushed keep their ids (0142)
  UPDATE public.business SET sync_type = 'cloud' WHERE id = l.o_id_business;
  -- the record (0048): written after sync_type is 'cloud' again, so the cloud's Log takes it
  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('sync_type', 'cloud', 'switch_cancelled', true), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('sync_type', 'cloud');
END
$$;
ALTER FUNCTION public.go_back_to_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.go_back_to_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.go_back_to_cloud() TO authenticated;

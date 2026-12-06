-- apply_owner_pos_password(p_id_business bigint, p_hash text, p_requested_at timestamptz) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   OWNER PASSWORD FROM THE CLOUD RULE: the shop PC takes the owner's new password set on the cloud
--            (request_owner_pos_password, read with get_sync_position): the owner's row gets the new hash and every
--            device logged in as the owner must log in again (login_valid_from, dated by fn_login_time, STAFF TOKEN RULE); a Log row says the
--            password was changed from the cloud; both sync back to the cloud as usual. Only the owner's row, never
--            another's: the row is the business's is_admin row, found here, never taken as an input.
--            Applied once per request (business_sync.pos_reset_at keeps the last one). A password the owner changed here
--            after asking on the cloud wins: the older request is noted and dropped.
-- INPUTS:    the business (the shop PC's own); the hash and when it was asked, as the cloud gave them
-- OUTPUT:    {"applied": true} or {"applied": false, "reason": "already" | "newer_here"}
-- TABLES:    staff (update: password_hash, login_valid_from), business_sync (lock, update: pos_reset_at), log (fn_log)
-- LOCKS:     the business lock (pg_advisory_xact_lock(id_business), the one every write takes first), then the business_sync
--            row, then the owner's staff row, FOR UPDATE
-- CHECKS:    a bcrypt hash and a time (INVALID_VALUE: anything else would lock the owner out); the owner's row with a
--            username login (NOT_FOUND); the business open on this PC (fn_block_on_lockdown on the staff row: SYNC_LOCKDOWN,
--            SERVER_REPLACED, BUSINESS_CLOSED: the request then waits on the cloud)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, NOT_FOUND, SYNC_LOCKDOWN, SERVER_REPLACED, BUSINESS_CLOSED

CREATE FUNCTION public.apply_owner_pos_password(p_id_business bigint, p_hash text, p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_last timestamptz; o record;
BEGIN
  IF p_requested_at IS NULL OR p_hash IS NULL OR p_hash !~ '^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a bcrypt hash and when it was asked', 'business_sync', p_id_business);
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT pos_reset_at INTO v_last FROM public.business_sync WHERE id_business = p_id_business FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such business on this server', 'business_sync', p_id_business); END IF;
  IF v_last >= p_requested_at THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'already'); END IF;
  SELECT id, login_valid_from INTO o FROM public.staff
   WHERE id_business = p_id_business AND is_admin AND username IS NOT NULL FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'the owner has no username login here', 'staff', NULL); END IF;
  UPDATE public.business_sync SET pos_reset_at = p_requested_at, updated_at = pg_catalog.now() WHERE id_business = p_id_business;
  -- changed here after the owner asked on the cloud: the newer password stays
  IF o.login_valid_from > p_requested_at THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'newer_here'); END IF;
  UPDATE public.staff SET password_hash = p_hash, login_valid_from = public.fn_login_time()
   WHERE id_business = p_id_business AND id = o.id;
  PERFORM public.fn_log(p_id_business, 'staff', o.id, 'update',
    pg_catalog.jsonb_build_object('password_changed', true, 'from', 'cloud', 'requested_at', p_requested_at), o.id, NULL);
  RETURN pg_catalog.jsonb_build_object('applied', true);
END
$$;
ALTER FUNCTION public.apply_owner_pos_password(bigint, text, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_owner_pos_password(bigint, text, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_owner_pos_password(bigint, text, timestamptz) TO fasolya_local_server;

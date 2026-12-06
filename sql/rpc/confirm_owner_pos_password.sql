-- confirm_owner_pos_password(p_requested_at timestamptz) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   OWNER PASSWORD FROM THE CLOUD RULE: the shop PC says it applied the owner's new password asked at
--            p_requested_at (apply_owner_pos_password); the waiting hash is removed from the cloud. Only that request:
--            if the owner asked again meanwhile, the newer one stays and goes next.
-- INPUTS:    when the applied request was asked (as get_sync_position gave it)
-- OUTPUT:    {"cleared": true when it was still the waiting request}
-- TABLES:    business_sync (update: pos_reset_hash, pos_reset_at)
-- LOCKS:     the business lock (fn_server_login); the row by its compare-and-set UPDATE (… AND pos_reset_at = p_requested_at)
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a time (INVALID_VALUE)
-- CALLED BY: the local server's sync worker (shop-pc/server/src/cloud/sync.ts), with its sync token
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never from
--            inputs (RPC ONLY RULE). Refuses every login that is not the business's active local server. No Log row: the
--            shop PC's Log row of the change is the record (P10 list).
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, INVALID_VALUE

CREATE FUNCTION public.confirm_owner_pos_password(p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  IF p_requested_at IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'when the password was asked', 'business_sync', v_biz); END IF;
  UPDATE public.business_sync SET pos_reset_hash = NULL, pos_reset_at = NULL, updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND pos_reset_at = p_requested_at;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('cleared', v_n > 0);
END
$$;
ALTER FUNCTION public.confirm_owner_pos_password(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.confirm_owner_pos_password(timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_owner_pos_password(timestamptz) TO authenticated;

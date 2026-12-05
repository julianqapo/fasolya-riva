-- 0222_owner_password_logout_time
--
-- RUNS ON: local
-- WHAT:    apply_owner_pos_password dates login_valid_from with fn_login_time (0221), like update_staff.
-- WHY:     The owner's new password set on the cloud logged the owner's devices out as of the PC's own clock; wrong, the old
--          logins stayed or the new ones were refused (the same as 0221). Example: the PC's clock a day behind, a phone still
--          logged in as the owner kept working after the owner changed the password from the cloud.
-- SAFE:    The same function with one changed date. Its own migration because the function exists on the shop PC only.
-- MATCHES: sql/rpc/apply_owner_pos_password.sql

-- rpc/apply_owner_pos_password.sql
CREATE OR REPLACE FUNCTION public.apply_owner_pos_password(p_id_business bigint, p_hash text, p_requested_at timestamptz)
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

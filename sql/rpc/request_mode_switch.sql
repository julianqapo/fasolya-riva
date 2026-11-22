-- request_mode_switch(p_to public.sync_type) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner asks to switch modes: to 'hybrid' (SWITCH FROM CLOUD TO HYBRID step 1; the owner's POS login must be set, LOCAL
--            LOGIN RULE) or to 'cloud' (SYNC BARRIER step 1, the local server drains then locks). Nothing is locked yet.
-- INPUTS:    see the signature
-- OUTPUT:    {...}
-- TABLES:    business_sync, business (update)
-- LOCKS:     the business lock (fn_staff_login), then the rows
-- CHECKS:    owner only; another mode, and the owner's POS login for hybrid (INVALID_VALUE)
-- CALLED BY: settings (owner)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.request_mode_switch(p_to public.sync_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_mode public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT sync_type INTO v_mode FROM public.business WHERE id = l.o_id_business;
  IF p_to IS NULL OR p_to = v_mode THEN PERFORM public.fn_raise('INVALID_VALUE', 'the business is already in this mode', 'business', l.o_id_business); END IF;
  IF p_to = 'hybrid' AND NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your POS username and password first', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.business_sync SET switch_requested_to = p_to::text, updated_at = pg_catalog.now() WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('switch_requested_to', p_to);
END
$$;
ALTER FUNCTION public.request_mode_switch(public.sync_type) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_mode_switch(public.sync_type) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_mode_switch(public.sync_type) TO authenticated;

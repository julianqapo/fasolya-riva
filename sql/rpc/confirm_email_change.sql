-- confirm_email_change(p_id_request bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   OWNER EMAIL CHANGE RULE, step 3: the owner typed the code from the new inbox on the screen still logged in
--            with the old email; Supabase checked the code and gave that screen a login for the new email, which calls
--            this function. It changes business.email to the new email and marks the request 'verified'. From then on
--            every login with the old email is refused (LOGIN_AGAIN) and the owner logs in with the new one.
-- INPUTS:    the request (the id request_email_change returned to the owner's screen)
-- OUTPUT:    {"email_changed": true}
-- TABLES:    business_email_change (update), business (update email), auth.users (read), log (insert, cloud mode)
-- LOCKS:     the business lock (fn_block_on_lockdown), then the request FOR UPDATE, then the business row (one UPDATE)
-- CHECKS:    a Supabase login whose confirmed email is exactly the request's new_email (NOT_FOUND otherwise: the same
--            answer as a request that does not exist); the request still pending (CHANGE_NOT_PENDING) and before its
--            expires_at; the email not taken meanwhile (EMAIL_TAKEN); the business not closed (BUSINESS_CLOSED).
--            A repeated call after success ("Try again") returns the same result and changes nothing.
-- CALLED BY: settings (owner), after the code is typed
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The business comes from the
--            request row; the caller proves only that they read the new inbox (RPC ONLY RULE).
-- ERRORS:    NOT_FOUND, CHANGE_NOT_PENDING, EMAIL_TAKEN, BUSINESS_CLOSED

CREATE FUNCTION public.confirm_email_change(p_id_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_email text; v_ok timestamptz; v_biz bigint; r record;
BEGIN
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = auth.uid();
  SELECT id_business INTO v_biz FROM public.business_email_change WHERE id = p_id_request;
  IF v_email IS NULL OR v_ok IS NULL OR v_biz IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'email change not found', 'business_email_change', p_id_request);
  END IF;
  PERFORM public.fn_block_on_lockdown(v_biz);   -- the business lock, and BUSINESS_CLOSED
  SELECT * INTO r FROM public.business_email_change WHERE id_business = v_biz AND id = p_id_request FOR UPDATE;
  IF r.new_email <> v_email THEN
    PERFORM public.fn_raise('NOT_FOUND', 'email change not found', 'business_email_change', p_id_request);
  END IF;
  IF r.status = 'verified' AND EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND email = v_email) THEN
    RETURN pg_catalog.jsonb_build_object('email_changed', true);   -- a retry after success
  END IF;
  IF r.status <> 'pending' OR r.expires_at <= pg_catalog.now() THEN
    PERFORM public.fn_raise('CHANGE_NOT_PENDING', 'this email change expired or was replaced: ask again', 'business_email_change', p_id_request);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  UPDATE public.business SET email = v_email WHERE id = v_biz;
  UPDATE public.business_email_change SET status = 'verified', verified_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = v_biz AND id = p_id_request;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(v_biz, 'business', v_biz, 'update', pg_catalog.jsonb_build_object('email_change', 'verified'), r.id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('email_changed', true);
END
$$;
ALTER FUNCTION public.confirm_email_change(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.confirm_email_change(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_email_change(bigint) TO authenticated;

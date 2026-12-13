-- set_payment_gateway_enabled(p_provider text, p_is_enabled boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: the owner lets customers pay online with a saved provider account, or stops it.
--            Switching on needs logins the provider accepted at their last check (test_passed); switching off is always
--            allowed. Works in both modes, like set_search_listing: a hybrid business sets it on its <type>.fasolya.com,
--            because payments run only on the cloud.
-- INPUTS:    p_provider     'zaincash', 'qicard' or 'fastpay'
--            p_is_enabled   true: customers may pay with it; false: they may not
-- OUTPUT:    {"provider", "is_enabled"}
-- TABLES:    business_payment_gateway (update)
-- LOCKS:     the business lock (fn_staff_login) → the row (FOR UPDATE)
-- CHECKS:    the owner only (fn_staff_login(NULL, true), NO_PERMISSION); a business that is not closed (BUSINESS_CLOSED);
--            a choice (INVALID_VALUE); a saved account (NOT_FOUND); switching on, a passed check (GATEWAY_NOT_TESTED)
-- RECORD:    no Log row (the cloud's Log of a hybrid business is read-only, SYNC LOCK GUARD): the row keeps who set it
--            (id_staff) and when (updated_at)
-- CALLED BY: the owner's Settings → Business page, Online payments card (staff app, on <type>.fasolya.com)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, BUSINESS_CLOSED, INVALID_VALUE, NOT_FOUND, GATEWAY_NOT_TESTED

CREATE FUNCTION public.set_payment_gateway_enabled(p_provider text, p_is_enabled boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_passed boolean;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  IF p_is_enabled IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'say whether customers may pay online', 'business_payment_gateway', l.o_id_business);
  END IF;
  SELECT id, test_passed INTO v_id, v_passed FROM public.business_payment_gateway
   WHERE id_business = l.o_id_business AND provider = p_provider FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no payment account saved for this provider', 'business_payment_gateway', l.o_id_business);
  END IF;
  IF p_is_enabled AND NOT v_passed THEN
    PERFORM public.fn_raise('GATEWAY_NOT_TESTED', 'the provider refused these logins at their last check: fix them first', 'business_payment_gateway', v_id);
  END IF;
  UPDATE public.business_payment_gateway SET is_enabled = p_is_enabled, id_staff = l.o_id_staff, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND id = v_id;
  RETURN pg_catalog.jsonb_build_object('provider', p_provider, 'is_enabled', p_is_enabled);
END
$$;
ALTER FUNCTION public.set_payment_gateway_enabled(text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_payment_gateway_enabled(text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_payment_gateway_enabled(text, boolean) TO authenticated;

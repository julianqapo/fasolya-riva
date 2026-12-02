-- set_my_customer_language(p_language text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer chooses their app language; it follows them to any phone (0199). Example: Lana reads Kurdish;
--            she signs in on her new phone and the app opens in Kurdish.
-- INPUTS:    the language: 'en', 'ar', 'syr' or 'ku'
-- OUTPUT:    {"id": the customer}
-- TABLES:    customer (update)
-- LOCKS:     the customer's own row (one UPDATE; nothing read decides it)
-- CHECKS:    a customer login with an account (fn_customer_login, NOT_FOUND); one of the four languages (INVALID_VALUE;
--            the table's customer_language_check holds the same)
-- CALLED BY: the customer app, on every change of language (session.tsx: useSaveChoices, through the cloud API)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.set_my_customer_language(p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();

  IF p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose en, ar, syr or ku', NULL, NULL);
  END IF;
  UPDATE public.customer SET language = p_language WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.set_my_customer_language(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_customer_language(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_customer_language(text) TO authenticated;

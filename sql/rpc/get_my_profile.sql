-- get_my_profile() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The caller's own customer account: name, email, nickname, look (light, dark or system) and language, for the customer app's
--            profile and settings. Logins cannot read a customer's name or email from the table (CUSTOMER NAME READ RULE),
--            so the customer reads their own through this function.
-- INPUTS:    none
-- OUTPUT:    {id, name, email, nickname, color_mode, language, photo_choice, photo_path, enable_chat}, or NULL
--            when the account has no customer row yet (photo: 0148; enable_chat: 0153; language: 0199, NULL = never chosen)
-- TABLES:    customer (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (fn_customer_login: not staff, not a server, not a deleted account)
-- CALLED BY: customer app, profile and settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE

CREATE FUNCTION public.get_my_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id', c.id, 'name', c.name, 'email', c.email, 'nickname', c.nickname,
            'color_mode', c.color_mode, 'language', c.language,
            'photo_choice', c.photo_choice, 'photo_path', c.photo_path,
            'enable_chat', c.enable_chat) FROM public.customer c WHERE c.id = v_me);
END
$$;
ALTER FUNCTION public.get_my_profile() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;

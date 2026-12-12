-- fn_customer_uid() RETURNS uuid
--
-- RUNS ON:   cloud only (customers only talk to the cloud), but it touches no table, so the file is installed on both,
--            like fn_customer_login.
-- PURPOSE:   The one login check of the customer side (ONE LOGIN TWO APPS RULE): any Supabase login is a customer, also an
--            owner's email login; the shop's own logins never are (a POS staff login: id_staff with no email; the shop PC:
--            login_kind). fn_customer_login adds the "not a deleted account" check on top; register_customer calls this one
--            alone, because it is the one function a deleted account may call: it opens a new account (0081).
-- INPUTS:    none (reads the JWT claims)
-- OUTPUT:    the login's id (= auth.uid())
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    a Supabase login: a uid, no login_kind, an email when it carries id_staff, and not made with a password
--            (amr method 'password', 0186: customers log in with an email code, EMAIL CODE LOGIN RULE, or a passkey, PASSKEY
--            SIGN-UP RULE, whose method is not 'password') (NO_PERMISSION)
-- CALLED BY: fn_customer_login, register_customer
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.fn_customer_uid()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_uid uuid := auth.uid();
BEGIN
  -- ONE LOGIN TWO APPS RULE (0079): an owner's email login is also a customer; a POS staff login and the shop PC never are
  -- EMAIL CODE LOGIN RULE (0186): a login made with a password (Supabase's own sign-up, never the app) is no customer
  IF v_uid IS NULL OR v_claims ? 'login_kind' OR (v_claims ? 'id_staff' AND NOT v_claims ? 'email')
     OR COALESCE(v_claims -> 'amr', '[]'::jsonb) @> '[{"method":"password"}]' THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a customer login', NULL, NULL);
  END IF;
  RETURN v_uid;
END
$$;
ALTER FUNCTION public.fn_customer_uid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_uid() FROM PUBLIC;

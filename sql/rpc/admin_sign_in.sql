-- admin_sign_in() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app calls it right after the email code is entered (ADMIN LOGIN RULE). The first time, it links
--            the Supabase login to the admin_user row of the same email (id_auth_user was empty: the first admin,
--            support@fasolya.com, is written by migration 0379, and a new admin by admin_add_admin, before either ever
--            signed in). Afterwards it only answers who the admin is.
--            Why by email and the code: an admin row is made before its person has a Supabase login, and only the code
--            proves the person reads that mailbox. Example: support@fasolya.com signs in for the first time; the code
--            reaches the company mailbox, and the row is linked to that login for good.
-- INPUTS:    none (the login: its id, its email, its code)
-- OUTPUT:    {"id": <admin_user.id>, "email": "..."}
-- TABLES:    admin_user (read; update: id_auth_user, the first time)
-- LOCKS:     the admin lock (pg_advisory_xact_lock(3, 0)), then the row by its UPDATE
-- CHECKS:    a login already linked to an admin not switched off, or an email that is an admin's not yet linked
--            (NO_PERMISSION; a login linked to a switched-off admin is refused, never moved to another row); an email code
--            typed (EMAIL_LOGIN_NEEDED: a password login made through Supabase's own sign-up proves no mailbox)
-- CALLED BY: the admin app, after sign-in
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login, never from
--            inputs. No admin_action row: linking is signing in, not a change. No Log row (no business).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED

CREATE FUNCTION public.admin_sign_in()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_uid uuid := auth.uid(); v_email text := pg_catalog.lower(pg_catalog.btrim(auth.jwt() ->> 'email'));
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(3, 0);
  SELECT id, email, disabled_at, id_auth_user INTO r FROM public.admin_user WHERE id_auth_user = v_uid;
  IF NOT FOUND THEN   -- not linked yet: the row of this email, waiting for its first sign-in
    SELECT id, email, disabled_at, id_auth_user INTO r FROM public.admin_user WHERE email = v_email AND id_auth_user IS NULL FOR UPDATE;
  END IF;
  IF v_uid IS NULL OR r.id IS NULL OR r.disabled_at IS NOT NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not an admin', NULL, NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                                                    THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
                  WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'an admin signs in with a code sent to the email', 'admin_user', r.id);
  END IF;
  IF r.id_auth_user IS NULL THEN
    UPDATE public.admin_user SET id_auth_user = v_uid WHERE id = r.id;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', r.id, 'email', r.email);
END
$$;
ALTER FUNCTION public.admin_sign_in() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_sign_in() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_sign_in() TO authenticated;

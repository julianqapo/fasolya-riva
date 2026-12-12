-- set_my_customer_email() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Saves on the customer's row the email their login now has, after they added one on Account and typed the
--            code Supabase sent to it (PASSKEY SIGN-UP RULE). It takes no input: the email is the login's own, which
--            Supabase changes only once the code proved the inbox, so nobody can save an address they do not hold.
--            Example: Sara signed up with Face ID, adds sara@mail.com, types the code; Account shows sara@mail.com, and
--            she can now also sign in with an email code, e.g. on a new phone.
-- INPUTS:    none
-- OUTPUT:    {"id": the customer, "email": the email saved}
-- TABLES:    customer (update)
-- LOCKS:     the customer's own row (one UPDATE); the customer_email_key UNIQUE index for "one live account per email"
-- CHECKS:    a customer login with an account (fn_customer_login, NOT_FOUND); a real email on the login, not the
--            stand-in of a Face ID account (INVALID_VALUE); not another live customer's (EMAIL_TAKEN)
-- CALLED BY: the customer app, Account → Add email, after the code was accepted (through the cloud API)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND, INVALID_VALUE, EMAIL_TAKEN

CREATE FUNCTION public.set_my_customer_email()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_email text;
BEGIN
  v_me := public.fn_customer_login();
  v_email := public.fn_customer_email();
  IF v_email IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'this login has no confirmed email yet', 'customer', NULL); END IF;

  BEGIN
    UPDATE public.customer SET email = v_email WHERE id = v_me AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another account uses this email', 'customer', NULL);
  END;
  RETURN pg_catalog.jsonb_build_object('id', v_me, 'email', v_email);
END
$$;
ALTER FUNCTION public.set_my_customer_email() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_customer_email() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_customer_email() TO authenticated;

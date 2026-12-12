-- fn_customer_email() RETURNS text
--
-- RUNS ON:   cloud only (customers only talk to the cloud)
-- PURPOSE:   The login's real email, or NULL when it has none: an account made with Face ID or a fingerprint carries a
--            stand-in address only Fasolya owns (<random>@passkey.fasolya.com, PASSKEY SIGN-UP RULE), which no inbox
--            receives. Supabase needs a confirmed email to let a login use a passkey; the customer never typed one, so it
--            is never saved on their row or shown to them. Example: Sara signs up with Face ID; Account says "No email yet".
-- INPUTS:    none (reads the JWT's email, which Supabase sets only once the address is confirmed)
-- OUTPUT:    the email in small letters, or NULL
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: register_customer, set_my_customer_email
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_customer_email()
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN v.e LIKE '%@passkey.fasolya.com' THEN NULL ELSE v.e END
    FROM (SELECT NULLIF(pg_catalog.lower(pg_catalog.btrim(auth.jwt() ->> 'email')), '') AS e) v
$$;
ALTER FUNCTION public.fn_customer_email() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_email() FROM PUBLIC;

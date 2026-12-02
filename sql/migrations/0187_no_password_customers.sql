-- 0187_no_password_customers
--
-- RUNS ON: both
-- WHAT:    EMAIL CODE LOGIN RULE: fn_customer_uid refuses a login made with a password (amr method 'password'):
--          NO_PERMISSION, so no customer function accepts it.
-- WHY:     customers log in only with a code sent to their email. Example: someone signs up through Supabase's own
--          sign-up address as "sara@…" with a password, never proving they hold Sara's mailbox, and orders as her.
-- MATCHES: sql/rpc/fn_customer_uid.sql; sql/RULES.md EMAIL CODE LOGIN RULE, ONE LOGIN TWO APPS RULE

-- rpc/fn_customer_uid.sql
CREATE OR REPLACE FUNCTION public.fn_customer_uid()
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

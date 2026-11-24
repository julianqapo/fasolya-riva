-- 0081_customer_login_check_in_one_place
--
-- RUNS ON: both
-- WHAT:    The customer login check (a Supabase login, never a POS staff login or the shop PC) moves into the new
--          fn_customer_uid; fn_customer_login calls it and adds the "not a deleted account" check, as before.
-- WHY:     register_customer must let a deleted account in, to open a new one (0082, ONE LOGIN TWO APPS RULE point 4), while
--          every other customer function still refuses it; one copy of the login check, so the two can never drift apart.
-- MATCHES: sql/rpc/fn_customer_uid.sql, sql/rpc/fn_customer_login.sql

-- rpc/fn_customer_uid.sql
CREATE FUNCTION public.fn_customer_uid()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v_claims jsonb := auth.jwt(); v_uid uuid := auth.uid();
BEGIN
  -- ONE LOGIN TWO APPS RULE (0079): an owner's email login is also a customer; a POS staff login and the shop PC never are
  IF v_uid IS NULL OR v_claims ? 'login_kind' OR (v_claims ? 'id_staff' AND NOT v_claims ? 'email') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a customer login', NULL, NULL);
  END IF;
  RETURN v_uid;
END
$$;
ALTER FUNCTION public.fn_customer_uid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_uid() FROM PUBLIC;

-- rpc/fn_customer_login.sql
CREATE OR REPLACE FUNCTION public.fn_customer_login()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := public.fn_customer_uid();   -- the login check, kept in one place (0081)
  v_deleted boolean;
BEGIN
  -- a deleted account does nothing any more (the table exists only on the cloud, WHERE EACH TABLE EXISTS)
  IF pg_catalog.to_regclass('public.customer') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.customer WHERE id = $1 AND is_deleted)' INTO v_deleted USING v_uid;
    IF v_deleted THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'this account was deleted', 'customer', NULL); END IF;
  END IF;
  RETURN v_uid;
END
$$;

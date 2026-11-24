-- 0079_owner_login_is_also_a_customer
--
-- RUNS ON: both
--          (fn_customer_login is installed on both; only the cloud's customer functions call it)
-- WHAT:    fn_customer_login accepts an owner's email login as a customer. It refuses only the shop's own logins: a POS
--          staff login (id_staff with no email) and the shop PC (login_kind). ONE LOGIN TWO APPS RULE.
-- WHY:     One email and password open both apps; the app decides the role. Before, a login whose email owns a business
--          was refused by every customer function. Example: Omar owns a bakery; he opens the customer app with the same
--          email to order at Riva's café and gets "not a customer login"; a customer who later signed up a business
--          could no longer answer a debt or delete the customer account.
-- MATCHES: sql/rpc/fn_customer_login.sql; sql/RULES.md ONE LOGIN TWO APPS RULE

-- rpc/fn_customer_login.sql
CREATE OR REPLACE FUNCTION public.fn_customer_login()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_uid uuid := auth.uid();
  v_deleted boolean;
BEGIN
  -- ONE LOGIN TWO APPS RULE (0079): an owner's email login is also a customer; a POS staff login and the shop PC never are
  IF v_uid IS NULL OR v_claims ? 'login_kind' OR (v_claims ? 'id_staff' AND NOT v_claims ? 'email') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a customer login', NULL, NULL);
  END IF;
  -- a deleted account does nothing any more (the table exists only on the cloud, WHERE EACH TABLE EXISTS)
  IF pg_catalog.to_regclass('public.customer') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM public.customer WHERE id = $1 AND is_deleted)' INTO v_deleted USING v_uid;
    IF v_deleted THEN PERFORM public.fn_raise('CUSTOMER_INACTIVE', 'this account was deleted', 'customer', NULL); END IF;
  END IF;
  RETURN v_uid;
END
$$;

-- fn_customer_login() RETURNS uuid
--
-- RUNS ON:   cloud only (customers only talk to the cloud), but it touches no cloud-only table,
--            so the file is installed on both and only the cloud's customer functions call it.
-- PURPOSE:   The first line of every customer function: the customer is auth.uid(), never an
--            input (CUSTOMER FROM LOGIN RULE). Any Supabase login is a customer here, also an owner's email login
--            (ONE LOGIN TWO APPS RULE, 0079: the app decides the role). Only the shop's own logins are refused: a POS
--            staff login (id_staff with no email, signed by a login server) and the shop PC (login_kind). A deleted
--            account is refused too, so it can no longer order, chat, gift, join, or save a push subscription
--            (owner's decision, 2026-11-22).
-- INPUTS:    none
-- OUTPUT:    the customer's id (= auth.uid()).
-- TABLES:    customer (read, on the cloud only: the check is skipped where the table does not exist, the local server)
-- LOCKS:     none
-- CHECKS:    a Supabase login (fn_customer_uid: a uid, no login_kind, and an email when it carries id_staff, NO_PERMISSION);
--            not a deleted account (CUSTOMER_INACTIVE).
-- CALLED BY: every customer function (checkout_order, join_reservation, chat, …).
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE.

CREATE FUNCTION public.fn_customer_login()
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
ALTER FUNCTION public.fn_customer_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_login() FROM PUBLIC;

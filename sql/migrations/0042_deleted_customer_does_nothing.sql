-- 0042_deleted_customer_does_nothing
--
-- RUNS ON: both
-- WHAT:    fn_customer_login, the first line of every customer function, refuses a deleted account (CUSTOMER_INACTIVE).
--          The check reads customer only where that table exists (the cloud); on the local server nothing changes.
-- WHY:     Owner's decision, 2026-11-22: a deleted account must not do or receive anything. Before, each function had
--          its own check and save_push_subscription had none. Example: Omar deletes his account, and his phone still
--          saved a new push subscription, so he would have kept getting notifications.
-- MATCHES: sql/rpc/fn_customer_login.sql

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
  IF v_uid IS NULL OR v_claims ? 'id_staff' OR v_claims ? 'login_kind' THEN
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

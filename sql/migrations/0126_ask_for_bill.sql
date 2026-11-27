-- 0126_ask_for_bill
--
-- RUNS ON: cloud
-- WHAT:    New ask_for_bill: a customer seated at a table in the app asks for the bill; the bill they joined gets
--          bill_requested_at (0125), and the Floor shows "Wants bill". For a hybrid business it is saved on the cloud copy
--          only, past the SYNC LOCK GUARD for this one field (0125); the shop's copy wins on the next sync.
-- WHY:     Owner's decision, 2026-11-27: the customer and the waiter both ask for the bill. It reads join_table, which
--          exists on the cloud only, so it is its own migration (one migration never mixes groups).
-- SAFE:    A new function; no table changes.
-- MATCHES: sql/rpc/ask_for_bill.sql

-- sql/rpc/ask_for_bill.sql
CREATE FUNCTION public.ask_for_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; v_closed boolean; v_at timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  SELECT id_reservation INTO v_bill FROM public.join_table
   WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged FOR SHARE;
  IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'you are not seated at a table of this business', 'join_table', NULL); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF NOT FOUND OR v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', v_bill); END IF;
  -- the SYNC LOCK GUARD lets this one field through for this transaction only (fn_mirror_guard)
  PERFORM pg_catalog.set_config('app.bill_request', 'on', true);
  UPDATE public.reservation SET bill_requested_at = COALESCE(bill_requested_at, pg_catalog.now())
   WHERE id_business = p_id_business AND id = v_bill
  RETURNING bill_requested_at INTO v_at;
  PERFORM pg_catalog.set_config('app.bill_request', '', true);
  RETURN pg_catalog.jsonb_build_object('id', v_bill, 'bill_requested_at', v_at);
END
$$;
ALTER FUNCTION public.ask_for_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_for_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_for_bill(bigint) TO authenticated;

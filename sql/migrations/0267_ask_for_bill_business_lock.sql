-- 0267_ask_for_bill_business_lock
--
-- RUNS ON: cloud
-- WHAT:    ask_for_bill takes the business lock first (fn_block_on_lockdown), before the customer's seat and the bill.
-- WHY:     Saving the bill takes the business lock anyway (the synced table's trigger), and every staff writer takes it
--          before the bill; taken after the bill, the two waited on each other and Postgres cancelled one. Example: Sara
--          asks for the bill as the waiter takes her payment; one of the two got a raw database error (LOCK BEFORE READ RULE:
--          the lock order). It now also answers BUSINESS_CLOSED for a closed business, which the customer app already words.
-- SAFE:    Only the function changes, same inputs and output.
-- MATCHES: sql/rpc/ask_for_bill.sql

-- rpc/ask_for_bill.sql
CREATE OR REPLACE FUNCTION public.ask_for_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; v_closed boolean; v_at timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM public.fn_block_on_lockdown(p_id_business);   -- LOCK ORDER: the business lock before the seat and the bill (0267)
  SELECT id_reservation INTO v_bill FROM public.join_table
   WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged FOR UPDATE;
  IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'you are not seated at a table of this business', 'join_table', NULL); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF NOT FOUND OR v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', v_bill); END IF;
  -- the SYNC LOCK GUARD lets this one field through for this transaction only (fn_mirror_guard)
  PERFORM pg_catalog.set_config('app.bill_request', 'on', true);
  UPDATE public.reservation SET bill_requested_at = COALESCE(bill_requested_at, pg_catalog.now())
   WHERE id_business = p_id_business AND id = v_bill
  RETURNING bill_requested_at INTO v_at;
  PERFORM pg_catalog.set_config('app.bill_request', '', true);
  -- the seat keeps this ask too (0184): the shop PC of a hybrid business takes it from here
  UPDATE public.join_table SET bill_requested_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged;
  RETURN pg_catalog.jsonb_build_object('id', v_bill, 'bill_requested_at', v_at);
END
$$;
ALTER FUNCTION public.ask_for_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_for_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_for_bill(bigint) TO authenticated;


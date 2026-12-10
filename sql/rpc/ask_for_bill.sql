-- ask_for_bill(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   A customer seated at a table in the app asks for the bill: the bill they joined gets bill_requested_at, and the
--            Floor shows the table "Wants bill" (owner, 2026-11-27). Asking again keeps the first time. The mark ends by
--            itself when the bill is paid in full or closed (trg_reservation_clear_bill_request).
--            Hybrid business: saved on the cloud copy only, past the SYNC LOCK GUARD for this one field (app.bill_request,
--            set for this transaction only); the shop's copy wins on the next sync (owner's decision, 2026-11-27). So the
--            request is also kept on the customer's seat (join_table.bill_requested_at, cloud only, never synced over:
--            0184), where the shop PC finds it (list_bill_requests) and marks the bill on its own database
--            (apply_bill_request), so the waiter's Floor shows "Wants bill". Asking again sets the seat's time again: after
--            the waiter brought the bill, a second ask is a new request.
-- INPUTS:    p_id_business  the business whose table the customer sits at (a customer sits at one table per business)
-- OUTPUT:    {"id": the bill, "bill_requested_at": the time}
-- TABLES:    join_table (UPDATE bill_requested_at), reservation (UPDATE bill_requested_at)
-- LOCKS:     the business lock first (fn_block_on_lockdown, 0267), then the caller's join row FOR UPDATE (a leave at the same
--            second waits), then the bill FOR UPDATE (LOCK BEFORE READ). Why the business lock first: saving the bill takes it
--            anyway (the synced table's trigger), and every staff writer takes it before the bill; taken after the bill, the two
--            waited on each other. Example: Sara asks for the bill as the waiter takes her payment; Postgres cancelled one.
-- CHECKS:    a customer login (fn_customer_login: NO_PERMISSION, CUSTOMER_INACTIVE); the business exists and is open
--            (NOT_FOUND, BUSINESS_CLOSED); seated at an open table of that
--            business (NOT_SEATED); the bill still open (BILL_CLOSED)
-- CALLED BY: customer app, at the table ("Ask for the bill"), through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input. Customer functions write no Log row (P10 list): the bill keeps the time itself.
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, NOT_FOUND, BUSINESS_CLOSED, NOT_SEATED, BILL_CLOSED

CREATE FUNCTION public.ask_for_bill(p_id_business bigint)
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

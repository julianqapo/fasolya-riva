-- apply_bill_request(p_id_business bigint, p_id_reservation bigint, p_requested_at timestamptz) RETURNS jsonb
--
-- RUNS ON:   local only
-- PURPOSE:   A customer's "Ask for the bill" reaches a hybrid shop (ask_for_bill, list_bill_requests): the shop PC program
--            marks the bill on its own database, so the waiter's Floor shows "Wants bill" and the request syncs back to the
--            cloud with the bill. The first ask's time is kept (as set_bill_request does). Not applied to a bill that is
--            closed, gone, or whose request a waiter already cleared after the customer asked (the waiter brought the bill
--            while the shop's internet was down: an old ask must not light the table again).
-- INPUTS:    the business (the shop PC's own); the bill and when the customer asked (both read from the cloud by the
--            program, never sent by a tablet)
-- OUTPUT:    {"applied": true} or {"applied": false, "reason": "closed" | "not_found" | "cleared_after"}
-- TABLES:    reservation (UPDATE bill_requested_at), log (read: the waiter's set_bill_request rows)
-- LOCKS:     the business lock (fn_block_on_lockdown); the bill FOR UPDATE (LOCK BEFORE READ)
-- CHECKS:    the time given, not in the future (INVALID_VALUE); the bill in this business and open; no waiter cleared its
--            request after that time
-- CALLED BY: the local server program (shop-pc/server/src/cloud/bill-requests.ts), its own role
-- ACCESS:    SECURITY DEFINER, granted only to fasolya_local_server, never to logins: it takes the business as an input.
--            SET search_path = ''. No Log row: the customer asked, not staff, and the bill keeps the time itself (as
--            ask_for_bill; P10 list).
-- ERRORS:    INVALID_VALUE; those of fn_block_on_lockdown

CREATE FUNCTION public.apply_bill_request(p_id_business bigint, p_id_reservation bigint, p_requested_at timestamptz)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closed boolean;
BEGIN
  IF p_requested_at IS NULL OR p_requested_at > pg_catalog.now() + interval '5 minutes' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'when the customer asked for the bill', 'reservation', p_id_reservation);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'not_found'); END IF;
  IF v_closed THEN RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'closed'); END IF;
  IF EXISTS (SELECT 1 FROM public.log g WHERE g.id_business = p_id_business AND g.table_name = 'reservation' AND g.record_id = p_id_reservation
               AND g.details ->> 'bill_requested' = 'false' AND g.created_at > p_requested_at) THEN
    RETURN pg_catalog.jsonb_build_object('applied', false, 'reason', 'cleared_after');
  END IF;
  -- already lit: nothing to write (and nothing to send to the cloud again); the first ask's time stays
  UPDATE public.reservation SET bill_requested_at = LEAST(p_requested_at, pg_catalog.now()), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_reservation AND bill_requested_at IS NULL;
  RETURN pg_catalog.jsonb_build_object('applied', true);
END
$$;
ALTER FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_bill_request(bigint, bigint, timestamptz) TO fasolya_local_server;

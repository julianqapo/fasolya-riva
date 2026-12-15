-- 0343_move_waits_for_late_online_payment
--
-- RUNS ON: cloud
-- WHAT:    switch_step('finish_to_cloud') refuses with PAYMENTS_IN_PROGRESS while an online payment is on its way to a bill
--          (fn_online_payments_waiting), and first locks the business's waiting tries (FOR UPDATE NOWAIT; one the payment sweep
--          holds right now is refused the same way).
-- WHY:     audit #21 (owner, 2026-12-15): the shop PC locks for the move only once no payment waits, and looks again every
--          round, but the payment sweep could confirm one between the PC's last look and this step. The cloud then took over
--          with the payment marked paid for the shop PC, which was locked for good, so it reached no bill: table 4 paid again
--          and Corrections listed Sara's 40,000 to give back. Now the step is refused, the PC's lock ends by its own 5 minutes,
--          the PC puts the payment on the bill, and the move is tried again. A try confirmed after this step finds the business
--          on the cloud and goes on its bill (finish_online_payment).
-- SAFE:    same inputs and answers; one more refusal, which the PC already treats as "wait" (PAYMENTS_IN_PROGRESS).
-- MATCHES: sql/rpc/switch_step.sql
-- TESTS:   sql_test/attack/95_pay_online_shop_pc.sql (OP09)

-- rpc/switch_step.sql
CREATE OR REPLACE FUNCTION public.switch_step(p_step text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_req text;
BEGIN
  SELECT switch_requested_to INTO v_req FROM public.business_sync WHERE id_business = v_biz;
  IF p_step = 'freeze_for_hybrid' AND v_req = 'hybrid' THEN
    -- ONLINE PAYMENT GATEWAY RULE point 11 (0307): not while a customer is still on the provider's page; no new try begins
    -- meanwhile (start_online_payment: PAYMENTS_PAUSED), so the PC asks again and freezes within 15 minutes
    IF public.fn_online_payments_waiting(v_biz) > 0 THEN
      PERFORM public.fn_raise('PAYMENTS_IN_PROGRESS', 'a customer is paying online; the copy starts once they finish', 'customer_online_payment', v_biz);
    END IF;
    UPDATE public.business SET sync_type = 'hybrid' WHERE id = v_biz;
    UPDATE public.business_sync SET last_applied_queue_id = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  -- step 3 only after step 2 froze the cloud (sync_type is already 'hybrid'): never two places taking writes at once
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' AND (SELECT sync_type FROM public.business WHERE id = v_biz) = 'hybrid' THEN
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSIF p_step = 'finish_to_cloud' AND v_req = 'cloud' THEN
    -- ONLINE PAYMENT GATEWAY RULE point 11 (0343, audit #21): not while an online payment is on its way to a bill. The PC
    -- looked a moment ago, but the payment sweep can confirm one meanwhile; taken over then, the bill would never get it. The
    -- tries still waiting are locked first, so one the sweep is confirming right now either finished before (counted below) or
    -- finishes after this step, on a business already on the cloud, which puts it on its bill (finish_online_payment).
    -- NOWAIT: a try held by the sweep is a payment on its way; never wait for it under the business lock.
    -- Example: Sara's Qi Card 40,000 is confirmed paid while the PC compares the copies; the step is refused, the PC's lock
    -- ends, the PC puts it on table 4's bill, and the move is tried again
    BEGIN
      PERFORM 1 FROM public.customer_online_payment WHERE id_business = v_biz AND status = 'pending' ORDER BY id FOR UPDATE NOWAIT;
    EXCEPTION WHEN lock_not_available THEN
      PERFORM public.fn_raise('PAYMENTS_IN_PROGRESS', 'a customer''s online payment is being confirmed; try again', 'customer_online_payment', v_biz);
    END;
    IF public.fn_online_payments_waiting(v_biz) > 0 THEN
      PERFORM public.fn_raise('PAYMENTS_IN_PROGRESS', 'an online payment is on its way to a bill on the shop PC; try again', 'customer_online_payment', v_biz);
    END IF;
    -- SYNC BARRIER step 4a (0142): the shared cloud counters go past this business's ids before the cloud writes for it
    PERFORM public.fn_move_cloud_counters(v_biz);
    -- APPROVAL CHECK, last time (0078): from now on set_pending_order_status refuses this business, so a line approved on the
    -- local server whose step 2 never reached the cloud is finished here, from the line itself (synced and compared by the
    -- barrier); otherwise the order would expire while it is on a bill
    UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at,
           updated_at = pg_catalog.now()
      FROM public.reservation_order ro
     WHERE p.id_business = v_biz AND p.status = 'pending'
       AND ro.id_business = v_biz AND ro.id_reservation_order_pending = p.id AND NOT ro.is_deleted;   -- 0219: a line taken off is on no bill
    UPDATE public.business SET sync_type = 'cloud' WHERE id = v_biz;
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'this step does not match the switch in progress', 'business_sync', v_biz);
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz));
END
$$;
ALTER FUNCTION public.switch_step(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.switch_step(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.switch_step(text) TO authenticated;

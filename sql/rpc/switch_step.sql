-- switch_step(p_step text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The cloud side of the mode-switch steps, called by the business's active local server: 'freeze_for_hybrid' (SWITCH FROM
--            CLOUD TO HYBRID step 2: the cloud stops taking writes, under the business lock; the cloud's sync position starts
--            again, SYNC POSITION RULE, because the fresh local database numbers its queue from 1), 'hybrid_started' (step 3: the local
--            server finished its download; the request is cleared), 'finish_to_cloud' (SYNC BARRIER step 4a: the cloud becomes
--            the source of truth; the request is cleared; an app order already on a bill whose approval never reached the
--            cloud is set approved, as the APPROVAL CHECK would have, 0078 (since 2026-12-07 there is none: the cloud approves
--            before the bill, sql/RULES.md Approval order); first, every id counter of a synced table is moved
--            past this business's highest id, fn_move_cloud_counters, 0142, so the cloud never hands it a number its local
--            server already used).
-- INPUTS:    the step
-- OUTPUT:    {"sync_type": now}
-- TABLES:    business, business_sync (update); customer_online_payment (read) at 'freeze_for_hybrid' and 'finish_to_cloud' (its waiting tries locked, 0343); reservation_order (read) and reservation_order_pending (update) at 'finish_to_cloud';
--            every synced table and its id counter (fn_move_cloud_counters) at 'finish_to_cloud'
-- LOCKS:     the business lock (fn_server_login); the waiting orders it approves by compare-and-set (… AND status = 'pending')
--            at 'finish_to_cloud', every synced table for a moment (fn_move_cloud_counters); at 'finish_to_cloud' first the
--            business's waiting online payments FOR UPDATE NOWAIT (0343)
-- CHECKS:    the active local server (NO_PERMISSION, SERVER_REPLACED); the matching request in progress, and for
--            'hybrid_started' the cloud already frozen by 'freeze_for_hybrid' (INVALID_VALUE); for 'freeze_for_hybrid' no
--            customer still paying online (PAYMENTS_IN_PROGRESS, fn_online_payments_waiting, ONLINE PAYMENT GATEWAY RULE
--            point 11, 0307: the PC asks again); for 'finish_to_cloud' none on its way to a bill (PAYMENTS_IN_PROGRESS, 0343:
--            one the sweep confirmed after the PC looked; the PC's lock ends, it takes the payment, and asks again)
-- CALLED BY: the local server program
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, INVALID_VALUE, SWITCH_BUSY (fn_move_cloud_counters: try the step again),
--            PAYMENTS_IN_PROGRESS (a customer still paying online: try the step again)

CREATE FUNCTION public.switch_step(p_step text)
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

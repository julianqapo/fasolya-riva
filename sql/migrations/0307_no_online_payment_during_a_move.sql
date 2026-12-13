-- 0307_no_online_payment_during_a_move
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 11: while the owner moves the business between the cloud and its shop PC
--          (business_sync.switch_requested_to set), start_online_payment refuses a new try (PAYMENTS_PAUSED), and the move
--          waits for the payments already started (fn_online_payments_waiting): get_sync_position tells the shop PC how many,
--          so it locks for the move back to the cloud only at 0; switch_step('freeze_for_hybrid') refuses while one is waiting
--          (PAYMENTS_IN_PROGRESS), so the PC asks again. The table holds the pause too (trg_online_payment_not_during_move).
-- WHY:     A payment that finished in the middle of a move reached no bill. Example: Sara pays 18,000 IQD with ZainCash
--          while Riva moves back to the cloud; the shop PC, already locked, cannot put it on table 4's bill, and the cloud
--          then lists it as paid after the bill closed, although table 4 is still open (owner, 2026-12-13: "just block the
--          payment if the restaurant is doing migration from cloud to local or vice versa").
-- SAFE:    Replaced functions with the same inputs, one new internal function, one guard trigger on new rows only (no saved
--          row is checked). Cloud only: the payments table is cloud only, and so are the three functions.
-- MATCHES: sql/rpc/fn_online_payments_waiting.sql; sql/triggers/fn_online_payment_not_during_move.sql;
--          sql/tables/customer_online_payment.sql; sql/rpc/start_online_payment.sql; sql/rpc/switch_step.sql;
--          sql/rpc/get_sync_position.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 11, SYNC BARRIER step 2,
--          SWITCH FROM CLOUD TO HYBRID step 2

-- rpc/fn_online_payments_waiting.sql
CREATE FUNCTION public.fn_online_payments_waiting(p_id_business bigint)
RETURNS integer
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.count(*)::integer
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
   WHERE p.id_business = p_id_business
     AND ((p.status = 'pending' AND p.created_at > pg_catalog.now() - interval '15 minutes')
       OR (p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL AND b.sync_type = 'hybrid'))
$$;
ALTER FUNCTION public.fn_online_payments_waiting(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payments_waiting(bigint) FROM PUBLIC;

-- rpc/start_online_payment.sql
CREATE OR REPLACE FUNCTION public.start_online_payment(p_request_key uuid, p_id_business bigint, p_choice text, p_amount numeric,
                                            p_provider text DEFAULT 'zaincash')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; r record; b record; v_gateway bigint; v_currency bigint; v_waiting numeric; v_left numeric;
  v_mine numeric; v_amount numeric; v_id bigint; v_prev record;
BEGIN
  v_me := public.fn_customer_login();
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key is needed', 'customer_online_payment', NULL);
  END IF;
  -- the business lock first, before the bill, the order every writer keeps (LOCK BEFORE READ RULE); a closed business stops here
  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- a "Try again" after a lost reply: the same try, never a second one
  SELECT p.id, p.amount, p.id_reservation INTO v_prev FROM public.customer_online_payment p
   WHERE p.id_customer = v_me AND p.request_key = p_request_key;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object('id', v_prev.id, 'amount', v_prev.amount, 'id_reservation', v_prev.id_reservation,
      'slug', (SELECT organization_slug FROM public.business WHERE id = p_id_business));
  END IF;

  SELECT j.id_reservation INTO v_bill FROM public.join_table j
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN
    PERFORM public.fn_raise('NOT_SEATED', 'you are not seated at a bill of this place', 'join_table', NULL);
  END IF;
  SELECT final_total, paid, is_discharged INTO r FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', v_bill);
  END IF;
  SELECT closed_at, subscribed_until, organization_slug INTO b FROM public.business WHERE id = p_id_business;
  IF b.closed_at IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', 'this place is closed', 'business', p_id_business);
  END IF;
  IF b.subscribed_until IS NULL OR b.subscribed_until < pg_catalog.now() THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED', 'this place does not take payments online right now', 'business', p_id_business);
  END IF;
  -- point 11 (0307): none while the place moves between the cloud and its shop PC, from the owner's request until the move
  -- ends or is cancelled; the move waits for the tries already started (fn_online_payments_waiting). The business lock above
  -- is the one request_mode_switch takes, so a try never begins in the middle of the request
  IF (SELECT switch_requested_to FROM public.business_sync WHERE id_business = p_id_business) IS NOT NULL THEN
    PERFORM public.fn_raise('PAYMENTS_PAUSED', 'this place is moving between the cloud and its shop PC; pay the cashier', 'business_sync', p_id_business);
  END IF;
  SELECT id INTO v_gateway FROM public.business_payment_gateway
   WHERE id_business = p_id_business AND provider = COALESCE(p_provider, 'zaincash') AND is_enabled;
  IF v_gateway IS NULL THEN
    PERFORM public.fn_raise('PAYMENTS_OFF', 'this place does not take payments online', 'business_payment_gateway', p_id_business);
  END IF;
  SELECT id INTO v_currency FROM public.currency WHERE id_business = p_id_business AND is_base AND code = 'IQD';
  IF v_currency IS NULL THEN
    PERFORM public.fn_raise('GATEWAY_CURRENCY', 'online payments take Iraqi dinars only', 'currency', p_id_business);
  END IF;

  SELECT COALESCE(SUM(amount), 0) INTO v_waiting FROM public.customer_online_payment
   WHERE id_business = p_id_business AND id_reservation = v_bill AND status = 'pending' AND created_at > pg_catalog.now() - interval '15 minutes';
  v_left := pg_catalog.floor(r.final_total - r.paid - v_waiting);
  IF v_left <= 0 THEN
    PERFORM public.fn_raise(CASE WHEN v_waiting > 0 THEN 'PAYMENT_WAITING' ELSE 'NOTHING_TO_PAY' END,
      'nothing is left to pay online on this bill', 'reservation', v_bill);
  END IF;

  IF p_choice = 'full' THEN
    v_amount := v_left;
  ELSIF p_choice = 'mine' THEN
    -- my dishes with my share of the discount, as get_my_bill's my_total, less what I already paid or am paying online
    SELECT CASE WHEN rr.total > 0 THEN pg_catalog.round(COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) * rr.final_total / rr.total)
                ELSE COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) END INTO v_mine
      FROM public.reservation rr LEFT JOIN public.reservation_order o ON o.id_business = rr.id_business AND o.id_reservation = rr.id
       AND NOT o.is_deleted AND o.id_customer = v_me
     WHERE rr.id_business = p_id_business AND rr.id = v_bill GROUP BY rr.total, rr.final_total;
    v_mine := v_mine - (SELECT COALESCE(SUM(amount), 0) FROM public.customer_online_payment
      WHERE id_business = p_id_business AND id_reservation = v_bill AND id_customer = v_me
        AND (status = 'paid' OR (status = 'pending' AND created_at > pg_catalog.now() - interval '15 minutes')));
    v_amount := LEAST(pg_catalog.floor(v_mine), v_left);
    IF v_amount <= 0 THEN
      PERFORM public.fn_raise('NOTHING_TO_PAY', 'your dishes are paid', 'reservation', v_bill);
    END IF;
  ELSIF p_choice = 'custom' THEN
    PERFORM public.fn_check_amount(p_amount, 'customer_online_payment', NULL);
    IF p_amount IS NULL OR p_amount <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'type an amount above 0', 'customer_online_payment', NULL);
    END IF;
    IF p_amount <> pg_catalog.trunc(p_amount) THEN
      PERFORM public.fn_raise('AMOUNT_DECIMALS', 'Iraqi dinars have no decimals', 'customer_online_payment', NULL);
    END IF;
    IF p_amount > v_left THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('at most %s is left to pay', v_left), 'reservation', v_bill);
    END IF;
    v_amount := p_amount;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'choose full, mine or custom', 'customer_online_payment', NULL);
  END IF;

  INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount,
    id_currency, request_key)
  VALUES (p_id_business, v_bill, v_me, v_gateway, v_amount, v_currency, p_request_key)
  RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id, 'amount', v_amount, 'slug', b.organization_slug, 'id_reservation', v_bill);
END
$$;
ALTER FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.start_online_payment(uuid, bigint, text, numeric, text) TO authenticated;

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

-- rpc/get_sync_position.sql
CREATE OR REPLACE FUNCTION public.get_sync_position()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s public.business_sync%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.business_sync WHERE id_business = v_biz;
  RETURN pg_catalog.jsonb_build_object('last_applied_queue_id', COALESCE(s.last_applied_queue_id, 0),
    'sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz),
    'switch_requested_to', s.switch_requested_to, 'switch_requested_at', s.switch_requested_at,
    -- 0307: during a move back to the cloud the PC locks only once no online payment is on its way to a bill
    'online_payments_waiting', CASE WHEN s.switch_requested_to IS NOT NULL THEN public.fn_online_payments_waiting(v_biz) ELSE 0 END,
    'pos_reset', CASE WHEN s.pos_reset_hash IS NOT NULL THEN pg_catalog.jsonb_build_object('hash', s.pos_reset_hash, 'requested_at', s.pos_reset_at) END);
END
$$;
ALTER FUNCTION public.get_sync_position() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_sync_position() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_sync_position() TO authenticated;

-- triggers/fn_online_payment_not_during_move.sql
CREATE FUNCTION public.fn_online_payment_not_during_move()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(NEW.id_business);
  IF (SELECT switch_requested_to FROM public.business_sync WHERE id_business = NEW.id_business) IS NOT NULL THEN
    PERFORM public.fn_raise('PAYMENTS_PAUSED', 'this place is moving between the cloud and its shop PC; pay the cashier', 'business_sync', NEW.id_business);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_not_during_move() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_not_during_move() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_not_during_move BEFORE INSERT ON public.customer_online_payment
  FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_not_during_move();

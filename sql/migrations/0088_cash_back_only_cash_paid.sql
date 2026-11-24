-- 0088_cash_back_only_cash_paid
--
-- RUNS ON: both
-- WHAT:    CASH BACK RULE. close_bill gives back what was paid above a bill's total in cash only up to the cash paid on
--          that bill (its cash payment and refund rows, change and cancellations included, in the base currency).
--          Above that, closing is refused with CASH_BACK_TOO_BIG, and staff choose card or transfer: the money goes back
--          the way it came in. Card and transfer payments, deposits and a cash overpayment's change work as before.
-- WHY:     the extra was handed back in cash whatever way it came in, and nothing checked that cash came in. Example: the
--          bill is 1,500; a waiter types a 100,000 card payment (no card is swiped) and closes the bill; the drawer
--          handed out 98,500 cash and the night count still matched. A cancelled booking deposit paid by card now goes
--          back to the card. Manager corrections (refund_bill, return_items, correct_transaction) are not changed.
-- MATCHES: sql/rpc/close_bill.sql; sql/RULES.md CASH BACK RULE, OPEN BILL RULE, ERROR LAYERS RULE, BOOKING DEPOSIT RULE

-- rpc/close_bill.sql
CREATE OR REPLACE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount bigint DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount bigint DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount bigint DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left bigint; v_base bigint; v_settled jsonb := '{}'::jsonb;
  c public.business_customer%ROWTYPE; t public.customer_order_tracking%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  IF r.is_discharged THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s is already closed', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_left := r.final_total - r.paid;

  IF v_left > 0 THEN
    IF p_settle_way = 'payment' THEN
      v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
        p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
    ELSIF p_settle_way = 'debt' THEN
      SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
      IF NOT FOUND THEN
        PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
      END IF;
      IF NOT c.is_active OR c.is_deleted THEN
        PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_business_customer, id_staff, note)
      VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt', v_left, 0, c.id, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('debt', v_left, 'id_business_customer', c.id);
    ELSIF p_settle_way = 'write_off' THEN
      IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
        PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
      END IF;
      IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
        PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
      END IF;
      INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
        amount_in_base_currency, id_staff, note)
      VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'write_off', v_left, 0, l.o_id_staff, p_note);
      v_settled := pg_catalog.jsonb_build_object('write_off', v_left);
    ELSE
      PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt or write_off', 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left < 0 THEN
    -- CASH BACK RULE: cash given back at closing is at most the cash that came in on this bill (in the base currency;
    -- change rows and cancellations count, they are cash rows too). Card or transfer money never leaves the drawer.
    IF COALESCE(p_refund_method, 'cash') = 'cash' AND -v_left > COALESCE((SELECT SUM(amount_in_base_currency)
         FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
          AND type IN ('payment', 'refund') AND payment_method = 'cash'), 0) THEN
      PERFORM public.fn_raise('CASH_BACK_TOO_BIG', pg_catalog.format('bill %s: %s would go back in cash, more than the cash paid on it',
        p_id_reservation, -v_left), 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
      amount, amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'refund', COALESCE(p_refund_method, 'cash'), v_left, 0, l.o_id_staff, 'paid above the total');
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left);
  END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: total %s, settled %s', r.id, r.final_total, r.paid), 'reservation', r.id);
  END IF;

  SELECT * INTO t FROM public.customer_order_tracking WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation FOR UPDATE;
  IF FOUND THEN
    IF t.status = 'preparing' THEN
      PERFORM public.fn_raise('ORDER_NOT_READY', 'the order is still being prepared', 'customer_order_tracking', t.id);
    ELSIF t.status = 'done' AND t.order_type = 'takeaway' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'picked_up');
    ELSIF t.status = 'done' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'shipping');
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    ELSIF t.status = 'shipping' THEN
      INSERT INTO public.order_status (id_business, id_customer_order_tracking, status) VALUES (l.o_id_business, t.id, 'delivered');
    END IF;
  END IF;

  PERFORM public.discharge_reservation(l.o_id_business, p_id_reservation);
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'is_discharged', pg_catalog.jsonb_build_object('old_value', false, 'new_value', true), 'settled', v_settled), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'settled', v_settled));
END
$$;
ALTER FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, bigint, bigint, public.payment_method, bigint, bigint, bigint, boolean, bigint, public.payment_method, text) TO authenticated;

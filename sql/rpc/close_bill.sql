-- close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
--   p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
--   p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
--   p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
--   p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
--   p_name text DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   THE final step of a bill, in one transaction: settles what is still open at this moment (a payment
--            with change and tip, a debt on a business customer, or a write-off), gives back what was paid
--            above the total (a refund, OPEN BILL RULE), finishes a takeaway or delivery order, then closes
--            the bill. 'split' (0229) puts what is left partly on a customer's debt and writes off the rest, the
--            two amounts together exactly what is left; the payments come before, through record_payment. Either the whole bill closes correctly, or nothing changes.
-- INPUTS:    p_request_key; the bill; how what is left is settled: 'payment' (with amount, currency, method,
--            change, tip / keep the change), 'debt' (with the business customer) or 'write_off' (with a
--            note); the method of a refund when paid above the total (cash first; cash only up to the cash
--            paid on the bill, CASH BACK RULE); a note; for a debt on a customer with the app, the debt request they
--            confirmed instead of the business customer (DEBT CONFIRMED FIRST RULE, 0235: the customer, the amount, their
--            name and phone come from the request), and the full name staff type when the account's name is already
--            another customer's (CUSTOMER NAME RULE; empty = the account's name)
-- OUTPUT:    {"id_reservation": the bill, "settled": what was saved}
-- TABLES:    reservation, business_customer, customer_order_tracking (lock), reservation_transaction, order_status
--            (insert), reservation_order (update), business_customer (insert, update: the app customer's row and the phone
--            they shared), log; debt_request through fn_debt_request_read (the cloud's table, or the shop PC's copy of the
--            cloud's answer)
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE (it also holds the bill's debt requests: every
--            staff writer of one takes the bill first); the business customer FOR UPDATE (bill → customer); the tracking row FOR UPDATE (by its trigger)
-- CHECKS:    permission 'take_payment', and 'write_off_bill' for a write-off with a note (WRITE-OFF PERMISSION
--            RULE, NOTE_REQUIRED); bill in this business (NOT_FOUND) and still open (BILL_CLOSED); a valid
--            way (INVALID_VALUE); amounts only with 'split', each 0 or more (INVALID_VALUE, NEGATIVE_VALUE), together
--            exactly what is left (BILL_UNPAID); a debt only on an active customer (CUSTOMER_INACTIVE); settled exactly
--            (BILL_UNPAID); a takeaway / delivery no longer 'preparing' (ORDER_NOT_READY); cash given back at most
--            the cash paid on the bill (CASH_BACK_TOO_BIG, CASH BACK RULE); a debt on a customer with the app only from
--            a request of this bill (NOT_FOUND) the customer confirmed (DEBT_NOT_CONFIRMED, DEBT_DENIED) for exactly this
--            amount (DEBT_AMOUNT_CHANGED), never with a business customer as well, nor a name without a request
--            (INVALID_VALUE); a business customer with the app needs a request (DEBT_NEEDS_CONFIRMATION); a new app
--            customer's name not another's (CUSTOMER_NAME_TAKEN)
-- CALLED BY: payment screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, BILL_CLOSED, INVALID_VALUE, NOTE_REQUIRED,
--            CUSTOMER_INACTIVE, BILL_UNPAID, ORDER_NOT_READY, CASH_BACK_TOO_BIG, DEBT_NEEDS_CONFIRMATION, DEBT_NOT_CONFIRMED,
--            DEBT_DENIED, DEBT_AMOUNT_CHANGED, CUSTOMER_NAME_TAKEN, DEBT_NEEDS_INTERNET (the shop PC), and those of fn_take_payment

CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
  p_name text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left numeric; v_base bigint; v_settled jsonb := '{}'::jsonb;
  c public.business_customer%ROWTYPE; t public.customer_order_tracking%ROWTYPE; v_debt numeric := 0; v_wo numeric := 0;
  v_req jsonb; v_name text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method,
    'da', p_debt_amount, 'wa', p_write_off_amount, 'dr', p_id_debt_request, 'n', p_name));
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

  -- REQUEST VALIDATION RULE: the split amounts belong to 'split' only, each 0 or more, and together exactly what is left
  -- (0229). Why exactly: anything else would close a bill that is not settled, or settle more than it owes.
  IF (p_debt_amount IS NOT NULL OR p_write_off_amount IS NOT NULL) AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a debt or write-off amount goes only with the settle way split', 'reservation', p_id_reservation);
  END IF;
  IF p_settle_way = 'split' THEN
    v_debt := COALESCE(p_debt_amount, 0); v_wo := COALESCE(p_write_off_amount, 0);
    IF v_debt < 0 OR v_wo < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'the debt and the write-off are 0 or more', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(v_debt, 'reservation', p_id_reservation);   -- NUMBER LIMIT RULE (0144), before adding them
    PERFORM public.fn_check_amount(v_wo, 'reservation', p_id_reservation);
    IF v_debt + v_wo <> GREATEST(v_left, 0) THEN
      PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: %s left, the debt and write-off make %s', p_id_reservation,
        GREATEST(v_left, 0), v_debt + v_wo), 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left > 0 AND p_settle_way = 'debt' THEN
    v_debt := v_left;
  ELSIF v_left > 0 AND p_settle_way = 'write_off' THEN
    v_wo := v_left;
  END IF;

  IF v_left > 0 AND p_settle_way = 'payment' THEN
    v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
      p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note);
  ELSIF v_left > 0 AND p_settle_way IS DISTINCT FROM 'debt' AND p_settle_way IS DISTINCT FROM 'write_off'
        AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt, write_off or split', 'reservation', p_id_reservation);
  END IF;
  -- DEBT CONFIRMED FIRST RULE (0235): a debt on a customer with the app comes from the request they confirmed, and only
  -- from it; a name is typed only for that customer's new row
  IF p_id_debt_request IS NOT NULL AND (v_debt = 0 OR p_id_business_customer IS NOT NULL)
     OR p_name IS NOT NULL AND p_id_debt_request IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt request goes alone with a debt, a name only with it', 'reservation', p_id_reservation);
  END IF;
  IF v_debt > 0 AND p_id_debt_request IS NOT NULL THEN
    v_req := public.fn_debt_request_read(l.o_id_business, p_id_reservation, p_id_debt_request);
    IF v_req IS NULL OR v_req ->> 'status' NOT IN ('pending', 'confirmed', 'denied') THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('no open debt request %s on bill %s', p_id_debt_request, p_id_reservation), 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'pending' THEN
      PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt yet', 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'denied' THEN
      PERFORM public.fn_raise('DEBT_DENIED', 'the customer said they do not owe this debt', 'debt_request', p_id_debt_request);
    END IF;
    IF (v_req ->> 'amount')::numeric <> v_debt THEN
      PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', pg_catalog.format('the customer confirmed %s, the debt is %s', v_req ->> 'amount', v_debt), 'debt_request', p_id_debt_request);
    END IF;
    SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id_customer = (v_req ->> 'id_customer')::uuid
       AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN
      v_name := COALESCE(NULLIF(pg_catalog.btrim(p_name), ''), v_req ->> 'name');
      IF pg_catalog.char_length(v_name) > 200 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', 'reservation', p_id_reservation);
      END IF;
      IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND NOT is_deleted
                   AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(v_name))) THEN
        PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'debt_request', p_id_debt_request);
      END IF;
      INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (l.o_id_business, v_name, (v_req ->> 'id_customer')::uuid)
      RETURNING * INTO c;
      PERFORM public.fn_log(l.o_id_business, 'business_customer', c.id, 'insert', pg_catalog.jsonb_build_object('from_debt_request', p_id_debt_request), l.o_id_staff, NULL);
    END IF;
    -- the phone they shared for this debt is the number staff call; kept on another customer already, that one has it
    IF c.phone_number IS DISTINCT FROM v_req ->> 'phone' AND NOT EXISTS (SELECT 1 FROM public.business_customer
         WHERE id_business = l.o_id_business AND NOT is_deleted AND phone_number = v_req ->> 'phone') THEN
      PERFORM public.fn_log(l.o_id_business, 'business_customer', c.id, 'update', pg_catalog.jsonb_build_object('phone_number',
        pg_catalog.jsonb_build_object('old_value', c.phone_number, 'new_value', v_req ->> 'phone')), l.o_id_staff, NULL);
      UPDATE public.business_customer SET phone_number = v_req ->> 'phone' WHERE id_business = l.o_id_business AND id = c.id RETURNING * INTO c;
    END IF;
  ELSIF v_debt > 0 THEN
    SELECT * INTO c FROM public.business_customer WHERE id_business = l.o_id_business AND id = p_id_business_customer FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
    END IF;
    IF c.id_customer IS NOT NULL THEN
      PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: ask them at the table to confirm the debt', 'business_customer', c.id);
    END IF;
  END IF;
  IF v_debt > 0 THEN
    IF NOT c.is_active OR c.is_deleted THEN
      PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
    END IF;
  END IF;
  IF v_wo > 0 THEN
    IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'write_off_bill') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission write_off_bill needed', 'staff', l.o_id_staff);
    END IF;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
    END IF;
  END IF;
  IF v_debt > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_business_customer, id_staff, note, id_debt_request)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'debt', v_debt, 0, c.id, l.o_id_staff, p_note, p_id_debt_request);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'id_business_customer', c.id);
  END IF;
  IF v_wo > 0 THEN
    INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
      amount_in_base_currency, id_staff, note)
    VALUES (l.o_id_business, p_id_reservation, v_base, 1, 'write_off', v_wo, 0, l.o_id_staff, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('write_off', v_wo);
  END IF;
  IF v_left < 0 THEN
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
ALTER FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text) TO authenticated;

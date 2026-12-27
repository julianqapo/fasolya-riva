-- close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
--   p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
--   p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
--   p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
--   p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
--   p_name text DEFAULT NULL, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL, p_pay_for numeric DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   THE final step of a bill, in one transaction: settles what is still open at this moment (a payment
--            with change and tip, a debt on a business customer, or a write-off), gives back what was paid
--            above the total (a refund, OPEN BILL RULE), finishes a takeaway or delivery order, then closes
--            the bill. 'split' (0229) puts what is left partly on a customer's debt and writes off the rest, the
--            two amounts together exactly what is left; the payments come before, through record_payment. With p_debts
--            (SEVERAL ON THE TAB RULE, 0253) the debt part is shared by several people at the table, each with their own
--            part (fn_close_debts). Either the whole bill closes correctly, or nothing changes.
-- INPUTS:    p_request_key; the bill; how what is left is settled: 'payment' (with amount, currency, method,
--            change, tip / keep the change), 'debt' (with the business customer) or 'write_off' (with a
--            note); the method of a refund when paid above the total (cash first; cash only up to the cash
--            paid on the bill, CASH BACK RULE); a note; for a debt on a customer with the app, the debt request they
--            confirmed instead of the business customer (DEBT CONFIRMED FIRST RULE, 0235: the customer, the amount, their
--            name and phone come from the request), and the full name staff type when the account's name is already
--            another customer's (CUSTOMER NAME RULE; empty = the account's name); or, with 'split', p_debts: the people who
--            each take a part on their tab, [{"id_business_customer" or "id_debt_request" (and "name"), "amount"}], 1 to 50,
--            in the order staff added them, instead of p_debt_amount, p_id_business_customer, p_id_debt_request and p_name
-- INPUTS (0276): p_refund_id_currency, the currency a refund when paid above the total is handed over in, any active one
--            (REFUND CURRENCY RULE); NULL = the base currency, sent only by an app one version back (Going back)
-- INPUTS (0412): p_pay_for, what the closing payment pays for, in the base currency (handed to fn_take_payment; NULL =
--            all that is left, for an app one version back); more than is left now is refused with BILL_CHANGED so extra
--            money from a stale screen is never turned into a tip or saved against a bill another tablet partly paid
-- OUTPUT:    {"id_reservation": the bill, "settled": what was saved}
-- TABLES:    reservation, business_customer, customer_order_tracking (lock), reservation_transaction, order_status
--            (insert), reservation_order (update), business_customer (insert, update: the app customer's row and the phone
--            they shared), log; debt_request through fn_debt_request_read (the cloud's table, or the shop PC's copy of the
--            cloud's answer)
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE (it also holds the bill's debt requests: every
--            staff writer of one takes the bill first); the business customer FOR UPDATE (bill → customer; several: all of
--            them first, in id order, fn_close_debts); the tracking row FOR UPDATE (by its trigger)
-- CHECKS:    permission 'take_payment', and 'corrections' for a write-off with a note (WRITE-OFF PERMISSION
--            RULE, NOTE_REQUIRED); bill in this business (NOT_FOUND) and still open (BILL_CLOSED); a valid
--            way (INVALID_VALUE); amounts only with 'split', each 0 or more (INVALID_VALUE, NEGATIVE_VALUE), together
--            exactly what is left (BILL_UNPAID); a debt only on an active customer (CUSTOMER_INACTIVE); settled exactly
--            (BILL_UNPAID; paid more than the total, PAID_TOO_MUCH); no payment, debt, write-off or split typed when
--            nothing is left to pay (BILL_ALREADY_PAID: another tablet paid meanwhile, 0257, 0416, 0431); no money (an amount, currency, method, change, tip,
--            keep the change or what it pays for) with 'debt', 'write_off' or 'split', and p_pay_for only with 'payment'
--            (INVALID_VALUE, 0279, 0412); p_pay_for above 0 and at most what is left now (NEGATIVE_VALUE, BILL_CHANGED, 0412);
--            a takeaway / delivery no longer 'preparing' (ORDER_NOT_READY); cash given back at most
--            the cash paid on the bill (CASH_BACK_TOO_BIG, CASH BACK RULE); a debt on a customer with the app only from
--            a request of this bill (NOT_FOUND) the customer confirmed (DEBT_NOT_CONFIRMED, DEBT_DENIED) for exactly this
--            amount (DEBT_AMOUNT_CHANGED), never with a business customer as well, nor a name without a request
--            (INVALID_VALUE); a business customer with the app needs a request (DEBT_NEEDS_CONFIRMATION); a new app
--            customer's name not another's (CUSTOMER_NAME_TAKEN); p_debts only with 'split' and without the one-person inputs,
--            each part a customer or a request with an amount above 0, each person once (INVALID_VALUE, NEGATIVE_VALUE)
-- CALLED BY: payment screen
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, BILL_CLOSED, INVALID_VALUE, NOTE_REQUIRED,
--            CUSTOMER_INACTIVE, BILL_UNPAID, PAID_TOO_MUCH, BILL_ALREADY_PAID, BILL_CHANGED, ORDER_NOT_READY, CASH_BACK_TOO_BIG, DEBT_NEEDS_CONFIRMATION, DEBT_NOT_CONFIRMED,
--            DEBT_DENIED, DEBT_AMOUNT_CHANGED, CUSTOMER_NAME_TAKEN, DEBT_NEEDS_INTERNET (the shop PC), and those of fn_take_payment

CREATE FUNCTION public.close_bill(p_request_key uuid, p_id_reservation bigint, p_settle_way text DEFAULT NULL, p_amount numeric DEFAULT NULL,
  p_id_currency bigint DEFAULT NULL, p_payment_method public.payment_method DEFAULT NULL, p_change_amount numeric DEFAULT 0,
  p_change_id_currency bigint DEFAULT NULL, p_tip_amount numeric DEFAULT 0, p_keep_change boolean DEFAULT false,
  p_id_business_customer bigint DEFAULT NULL, p_refund_method public.payment_method DEFAULT 'cash', p_note text DEFAULT NULL,
  p_debt_amount numeric DEFAULT NULL, p_write_off_amount numeric DEFAULT NULL, p_id_debt_request bigint DEFAULT NULL,
  p_name text DEFAULT NULL, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL, p_pay_for numeric DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; r public.reservation%ROWTYPE; v_left numeric; v_base bigint; v_settled jsonb := '{}'::jsonb;
  t public.customer_order_tracking%ROWTYPE; v_debt numeric := 0; v_wo numeric := 0; v_cust bigint; v_list jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'close_bill', pg_catalog.jsonb_build_object(
    'r', p_id_reservation, 'w', p_settle_way, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'ca', p_change_amount,
    'cc', p_change_id_currency, 't', p_tip_amount, 'k', p_keep_change, 'bc', p_id_business_customer, 'rm', p_refund_method,
    'da', p_debt_amount, 'wa', p_write_off_amount, 'dr', p_id_debt_request, 'n', p_name, 'ds', p_debts, 'rc', p_refund_id_currency,
    'pf', p_pay_for));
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

  -- REQUEST VALIDATION RULE: unknown settle way is refused even when nothing is left to pay (0431; 'none' is allowed when v_left <= 0)
  IF p_settle_way IS NOT NULL AND p_settle_way NOT IN ('payment', 'debt', 'write_off', 'split', 'none') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how the rest is settled: payment, debt, write_off or split', 'reservation', p_id_reservation);
  END IF;
  -- REQUEST VALIDATION RULE: the split amounts belong to 'split' only, each 0 or more, and together exactly what is left
  -- (0229). Why exactly: anything else would close a bill that is not settled, or settle more than it owes.
  IF (p_debt_amount IS NOT NULL OR p_write_off_amount IS NOT NULL OR p_debts IS NOT NULL) AND p_settle_way IS DISTINCT FROM 'split' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a debt or write-off amount goes only with the settle way split', 'reservation', p_id_reservation);
  END IF;
  -- MONEY ONLY WITH A PAYMENT (0279, 0412): money is saved only with 'payment', so with a debt, a write-off or a split it is
  -- refused, never dropped. Why: the cash was ignored without a word. Example: a 15,000 bill, 5,000 cash and the rest on
  -- the tab sent as one 'debt' close: all 15,000 went on the tab and the 5,000 was never recorded.
  IF p_settle_way IN ('debt', 'write_off', 'split')
     AND (p_amount IS NOT NULL OR p_id_currency IS NOT NULL OR p_payment_method IS NOT NULL OR COALESCE(p_change_amount, 0) <> 0
          OR p_change_id_currency IS NOT NULL OR COALESCE(p_tip_amount, 0) <> 0 OR COALESCE(p_keep_change, false)
          OR p_pay_for IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'money goes only with the settle way payment: save the payment first, then close',
      'reservation', p_id_reservation);
  END IF;
  -- what the closing payment pays for (0412): only with 'payment', above 0, checked before any arithmetic or closing
  IF p_pay_for IS NOT NULL THEN
    IF p_settle_way IS DISTINCT FROM 'payment' THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'money goes only with the settle way payment: save the payment first, then close',
        'reservation', p_id_reservation);
    END IF;
    IF p_pay_for <= 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'what this money pays for must be more than 0', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(p_pay_for, 'reservation', p_id_reservation);
  END IF;
  -- SEVERAL ON THE TAB RULE (0253): the people who each take a part on their tab, instead of the one-person inputs; each a
  -- customer or a confirmed request, with an amount (REQUEST VALIDATION RULE: its shape is checked before anything is read)
  IF p_debts IS NOT NULL AND (p_debt_amount IS NOT NULL OR p_id_business_customer IS NOT NULL OR p_id_debt_request IS NOT NULL
       OR p_name IS NOT NULL OR pg_catalog.jsonb_typeof(p_debts) <> 'array' OR pg_catalog.jsonb_array_length(p_debts) NOT BETWEEN 1 AND 50
       OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e
                   WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR pg_catalog.jsonb_typeof(e -> 'amount') IS DISTINCT FROM 'number'
                      OR (e ? 'id_business_customer') = (e ? 'id_debt_request')
                      OR COALESCE(e ->> 'id_business_customer', e ->> 'id_debt_request') !~ '^[0-9]{1,18}$'
                      OR e ? 'name' AND (NOT e ? 'id_debt_request' OR pg_catalog.jsonb_typeof(e -> 'name') <> 'string'))) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the people on the tab: each a customer or a confirmed request with an amount, 1 to 50, alone',
      'reservation', p_id_reservation);
  END IF;
  IF p_settle_way = 'split' THEN
    v_debt := COALESCE(p_debt_amount, 0); v_wo := COALESCE(p_write_off_amount, 0);
    IF p_debts IS NOT NULL THEN
      IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e WHERE (e ->> 'amount')::numeric < 0) THEN
        PERFORM public.fn_raise('NEGATIVE_VALUE', 'each part on the tab is more than 0', 'reservation', p_id_reservation);
      ELSIF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_debts) e WHERE (e ->> 'amount')::numeric = 0) THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'each part on the tab is more than 0', 'reservation', p_id_reservation);
      END IF;
      -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): each part, before adding them
      PERFORM public.fn_check_amount((e ->> 'amount')::numeric, 'reservation', p_id_reservation) FROM pg_catalog.jsonb_array_elements(p_debts) e;
      SELECT SUM((e ->> 'amount')::numeric) INTO v_debt FROM pg_catalog.jsonb_array_elements(p_debts) e;
    END IF;
    IF v_debt < 0 OR v_wo < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', 'the debt and the write-off are 0 or more', 'reservation', p_id_reservation);
    END IF;
    PERFORM public.fn_check_amount(v_debt, 'reservation', p_id_reservation);   -- NUMBER LIMIT RULE (0144), before adding them
    PERFORM public.fn_check_amount(v_wo, 'reservation', p_id_reservation);
    IF v_left > 0 AND v_debt + v_wo <> v_left THEN
      PERFORM public.fn_raise('BILL_UNPAID', pg_catalog.format('bill %s: %s left, the debt and write-off make %s', p_id_reservation,
        v_left, v_debt + v_wo), 'reservation', p_id_reservation);
    END IF;
  ELSIF v_left > 0 AND p_settle_way = 'debt' THEN
    v_debt := v_left;
  ELSIF v_left > 0 AND p_settle_way = 'write_off' THEN
    v_wo := v_left;
  END IF;

  -- money, debt, write-off or split typed for a bill with nothing left to pay is refused, never dropped (0257, 0416, 0431,
  -- CLEAR ERRORS): another tablet paid meanwhile, and closing would drop the money/tip or turn a stale debt/write-off into
  -- an unconfirmed cash refund when the bill is overpaid. Example: Omar records Sara's 45,000; at the same second Lana takes
  -- Ali's 45,000 cash or puts the bill on Ali's tab and taps Close: refused, so she reloads the bill instead.
  IF p_amount > 0 AND v_left <= 0 THEN
    PERFORM public.fn_raise('BILL_ALREADY_PAID', pg_catalog.format('bill %s is already paid (left %s): the money typed was not taken',
      p_id_reservation, v_left), 'reservation', p_id_reservation);
  ELSIF p_pay_for IS NOT NULL AND v_left <= 0 THEN
    PERFORM public.fn_raise('BILL_CHANGED', pg_catalog.format('only %s is left to pay now, not %s: look at the bill again',
      v_left, p_pay_for), 'reservation', p_id_reservation);
  ELSIF v_left <= 0 AND (p_settle_way IN ('payment', 'debt', 'write_off', 'split')
        OR p_id_business_customer IS NOT NULL OR p_id_debt_request IS NOT NULL OR p_name IS NOT NULL
        OR p_amount IS NOT NULL OR p_id_currency IS NOT NULL OR p_payment_method IS NOT NULL
        OR COALESCE(p_change_amount, 0) <> 0 OR p_change_id_currency IS NOT NULL OR COALESCE(p_tip_amount, 0) <> 0
        OR COALESCE(p_keep_change, false)) THEN
    PERFORM public.fn_raise('BILL_ALREADY_PAID', pg_catalog.format('bill %s is already paid (left %s): nothing left to settle',
      p_id_reservation, v_left), 'reservation', p_id_reservation);
  END IF;
  IF v_left > 0 AND p_settle_way = 'payment' THEN
    v_settled := public.fn_take_payment(l.o_id_business, l.o_id_staff, p_id_reservation, p_amount, p_id_currency,
      p_payment_method, p_change_amount, p_change_id_currency, p_tip_amount, p_keep_change, p_note, p_pay_for);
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
  -- each person's part on their tab, with every check of DEBT RULE and DEBT CONFIRMED FIRST RULE (fn_close_debt)
  IF p_debts IS NOT NULL THEN
    v_list := public.fn_close_debts(l.o_id_business, l.o_id_staff, p_id_reservation, v_base, p_debts, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'debts', v_list);
  ELSIF v_debt > 0 THEN
    v_cust := public.fn_close_debt(l.o_id_business, l.o_id_staff, p_id_reservation, v_base, p_id_business_customer, p_id_debt_request,
      p_name, v_debt, p_note);
    v_settled := v_settled || pg_catalog.jsonb_build_object('debt', v_debt, 'id_business_customer', v_cust);
  END IF;
  IF v_wo > 0 THEN
    -- ONE WRITE-OFF PERMISSION (0261): 'corrections', the one that also writes off a customer's debt (write_off_debt)
    IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections') THEN
      PERFORM public.fn_raise('NO_PERMISSION', 'permission corrections needed to write off', 'staff', l.o_id_staff);
    END IF;
    IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
      PERFORM public.fn_raise('NOTE_REQUIRED', 'a write-off needs a note saying why', 'reservation', p_id_reservation);
    END IF;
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
    -- REFUND CURRENCY RULE (0276): in the currency staff chose; the cash check above is in the base currency, by value
    v_settled := pg_catalog.jsonb_build_object('refund', -v_left, 'refund_money', public.fn_refund_money(l.o_id_business, l.o_id_staff,
      p_id_reservation, -v_left, COALESCE(p_refund_method, 'cash'), p_refund_id_currency, 'paid above the total'));
  END IF;

  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  -- more money than the bill (a payment with no change typed and the change not kept) has its own code (0256, CLEAR
  -- ERRORS): it is not unpaid. Example: 50,000 cash on a 45,000 bill; type the 5,000 change, or keep it as a tip
  IF r.paid > r.final_total THEN
    PERFORM public.fn_raise('PAID_TOO_MUCH', pg_catalog.format('bill %s: total %s, paid %s: type the change or keep it as a tip',
      r.id, r.final_total, r.paid), 'reservation', r.id);
  ELSIF r.paid <> r.final_total THEN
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
ALTER FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_bill(uuid, bigint, text, numeric, bigint, public.payment_method, numeric, bigint, numeric, boolean, bigint, public.payment_method, text, numeric, numeric, bigint, text, jsonb, bigint, numeric) TO authenticated;

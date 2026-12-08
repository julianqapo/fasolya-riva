-- fn_close_debt(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_base bigint, p_id_business_customer bigint,
--   p_id_debt_request bigint, p_name text, p_amount numeric, p_note text) RETURNS bigint
--
-- RUNS ON:   both
-- PURPOSE:   One person's part of a bill put on their tab while close_bill closes it (DEBT RULE, DEBT CONFIRMED FIRST
--            RULE): a business customer without the app, or a guest with the app through the request they confirmed for
--            exactly this amount (their business customer row is found by their account, or made with their name, and the
--            phone they shared is kept on it). Saves the one 'debt' row. close_bill calls it once for one person, or once per
--            person of its p_debts list (SEVERAL ON THE TAB RULE, 0253). Why one function: the checks of one person's part
--            are the same whether one or four people take part of the bill. (Before 0253 they lived inside close_bill.)
-- INPUTS:    the business and staff (from the caller's login), the bill, the base currency; either the business customer or
--            the confirmed debt request (and, with the request only, the full name staff typed when the account's name is
--            already another customer's); the amount (base currency, above 0, checked by the caller); the note
-- OUTPUT:    the business customer the debt went on
-- TABLES:    business_customer (lock, insert, update: the app customer's row and the phone they shared), reservation_transaction
--            (insert), log; debt_request through fn_debt_request_read (the cloud's table, or the shop PC's copy of its answer)
-- LOCKS:     the caller holds the bill FOR UPDATE (it also holds the bill's debt requests); the business customer FOR UPDATE
--            (bill → customer; close_bill takes several in id order first, SEVERAL ON THE TAB RULE)
-- CHECKS:    a customer or a request, not both, a name only with a request (INVALID_VALUE); the request is this bill's and
--            open (NOT_FOUND), confirmed (DEBT_NOT_CONFIRMED, DEBT_DENIED), for exactly this amount (DEBT_AMOUNT_CHANGED);
--            a new app customer's name not another's (CUSTOMER_NAME_TAKEN, at most 200 characters, INVALID_VALUE); a
--            business customer of this business (NOT_FOUND) without the app (DEBT_NEEDS_CONFIRMATION); an active customer
--            (CUSTOMER_INACTIVE)
-- CALLED BY: close_bill
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, NOT_FOUND, DEBT_NOT_CONFIRMED, DEBT_DENIED, DEBT_AMOUNT_CHANGED, CUSTOMER_NAME_TAKEN,
--            DEBT_NEEDS_CONFIRMATION, CUSTOMER_INACTIVE, DEBT_NEEDS_INTERNET (the shop PC, fn_debt_request_read)

CREATE FUNCTION public.fn_close_debt(p_id_business bigint, p_id_staff bigint, p_id_reservation bigint, p_id_base bigint,
  p_id_business_customer bigint, p_id_debt_request bigint, p_name text, p_amount numeric, p_note text)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE c public.business_customer%ROWTYPE; v_req jsonb; v_name text;
BEGIN
  -- DEBT CONFIRMED FIRST RULE (0235): a debt on a customer with the app comes from the request they confirmed, and only
  -- from it; a name is typed only for that customer's new row
  IF p_id_debt_request IS NOT NULL AND p_id_business_customer IS NOT NULL OR p_name IS NOT NULL AND p_id_debt_request IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt request goes alone with a debt, a name only with it', 'reservation', p_id_reservation);
  END IF;
  IF p_id_debt_request IS NOT NULL THEN
    v_req := public.fn_debt_request_read(p_id_business, p_id_reservation, p_id_debt_request);
    IF v_req IS NULL OR v_req ->> 'status' NOT IN ('pending', 'confirmed', 'denied') THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('no open debt request %s on bill %s', p_id_debt_request, p_id_reservation), 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'pending' THEN
      PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt yet', 'debt_request', p_id_debt_request);
    ELSIF v_req ->> 'status' = 'denied' THEN
      PERFORM public.fn_raise('DEBT_DENIED', 'the customer said they do not owe this debt', 'debt_request', p_id_debt_request);
    END IF;
    IF (v_req ->> 'amount')::numeric <> p_amount THEN
      PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', pg_catalog.format('the customer confirmed %s, the debt is %s', v_req ->> 'amount', p_amount), 'debt_request', p_id_debt_request);
    END IF;
    SELECT * INTO c FROM public.business_customer WHERE id_business = p_id_business AND id_customer = (v_req ->> 'id_customer')::uuid
       AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN
      v_name := COALESCE(NULLIF(pg_catalog.btrim(p_name), ''), v_req ->> 'name');
      IF pg_catalog.char_length(v_name) > 200 THEN
        PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', 'reservation', p_id_reservation);
      END IF;
      IF EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = p_id_business AND NOT is_deleted
                   AND pg_catalog.lower(pg_catalog.btrim(name)) = pg_catalog.lower(pg_catalog.btrim(v_name))) THEN
        PERFORM public.fn_raise('CUSTOMER_NAME_TAKEN', 'another customer has this name: type the full name', 'debt_request', p_id_debt_request);
      END IF;
      INSERT INTO public.business_customer (id_business, name, id_customer) VALUES (p_id_business, v_name, (v_req ->> 'id_customer')::uuid)
      RETURNING * INTO c;
      PERFORM public.fn_log(p_id_business, 'business_customer', c.id, 'insert', pg_catalog.jsonb_build_object('from_debt_request', p_id_debt_request), p_id_staff, NULL);
    END IF;
    -- the phone they shared for this debt is the number staff call; kept on another customer already, that one has it
    IF c.phone_number IS DISTINCT FROM v_req ->> 'phone' AND NOT EXISTS (SELECT 1 FROM public.business_customer
         WHERE id_business = p_id_business AND NOT is_deleted AND phone_number = v_req ->> 'phone') THEN
      PERFORM public.fn_log(p_id_business, 'business_customer', c.id, 'update', pg_catalog.jsonb_build_object('phone_number',
        pg_catalog.jsonb_build_object('old_value', c.phone_number, 'new_value', v_req ->> 'phone')), p_id_staff, NULL);
      UPDATE public.business_customer SET phone_number = v_req ->> 'phone' WHERE id_business = p_id_business AND id = c.id RETURNING * INTO c;
    END IF;
  ELSE
    SELECT * INTO c FROM public.business_customer WHERE id_business = p_id_business AND id = p_id_business_customer FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('customer %s not found', p_id_business_customer), 'business_customer', p_id_business_customer);
    END IF;
    IF c.id_customer IS NOT NULL THEN
      PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: ask them at the table to confirm the debt', 'business_customer', c.id);
    END IF;
  END IF;
  IF NOT c.is_active OR c.is_deleted THEN
    PERFORM public.fn_raise('CUSTOMER_INACTIVE', pg_catalog.format('customer %s cannot take a debt', c.id), 'business_customer', c.id);
  END IF;
  INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount,
    amount_in_base_currency, id_business_customer, id_staff, note, id_debt_request)
  VALUES (p_id_business, p_id_reservation, p_id_base, 1, 'debt', p_amount, 0, c.id, p_id_staff, p_note, p_id_debt_request);
  RETURN c.id;
END
$$;
ALTER FUNCTION public.fn_close_debt(bigint, bigint, bigint, bigint, bigint, bigint, text, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_close_debt(bigint, bigint, bigint, bigint, bigint, bigint, text, numeric, text) FROM PUBLIC;

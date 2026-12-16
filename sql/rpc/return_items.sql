-- return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
--   p_refund_way public.payment_method, p_note text, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   A customer brings items back (above all a shop's return the next day). Each returned line is cancelled
--            whole (its stock goes back to its batches); the units kept are put back on the bill from the same batches
--            in the same order, one row per batch with that batch's own cost, printed already. Units that came back
--            used or broken (p_back_to_stock false) are recorded as damaged on the batches they came back to. The same
--            line twice in one return is one return of the two together: the quantities are added first (0364). A fixed
--            ('amount') discount shrinks by the same share as the bill (RETURN DISCOUNT RULE). On a closed bill, what
--            was paid above the new total goes back as MONEY BACK says. On an open bill nothing is given back:
--            reservation.paid stays, and close_bill settles it (OPEN BILL RULE).
-- INPUTS:    p_request_key; the bill; p_items = [{"id_reservation_order": parent line, "quantity": units back}]; whether
--            the units can be sold again; how money goes back; a note saying why
-- INPUTS (0253): p_debts, whose tab the money comes off and how much: [{"id_business_customer", "amount"}] (base currency);
--            NULL = everyone on the bill's tab, the first put on it first; [] = nobody's (SEVERAL ON THE TAB RULE, fn_money_back)
-- INPUTS (0276): p_refund_id_currency, the currency the money goes back in, any active one (REFUND CURRENCY RULE); NULL =
--            the base currency, sent only by an app one version back (Going back)
-- OUTPUT:    {"id_reservation", "money_back"} (money_back.refund_money: what is handed over, in its currency)
-- TABLES:    reservation (lock), reservation_order (update, insert), product_finish_movement (insert), reservation_discount
--            (update), reservation_transaction (insert, only when the bill is closed), log
-- LOCKS:     business lock and staff row, request_key; the bill FOR UPDATE (its total read under that lock); the products
--            of the returned lines FOR UPDATE in id order, then each line's rows FOR UPDATE; the batches by the movement
--            triggers (bill → product → batch); the bill's discount row by its UPDATE
-- CHECKS:    permission 'corrections'; a note (NOTE_REQUIRED); bill in this business (NOT_FOUND); each item {id_reservation_order, quantity}
--            with a whole number and a number above 0 (INVALID_VALUE, 0193, 0364); the same line twice is added into one
--            quantity first (0364), then an active parent line of this bill (NOT_FOUND) with 0 < quantity <= what it holds (INVALID_VALUE)
-- CALLED BY: bill history screen, shop returns
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOTE_REQUIRED, NOT_FOUND, INVALID_VALUE, INSUFFICIENT_FUNDS,
--            QUANTITY_DECIMALS, NUMBER_TOO_BIG (a quantity back, NUMBER LIMIT RULE, 0144), CUSTOMER_REMOVED (fn_money_back, 0252), BILL_CHANGED,
--            REFUND_MORE_THAN_PAID (fn_money_back, 0253),
--            PRODUCT_REMOVED (stock going back on a removed product, by trigger: REMOVED PRODUCT RULE, 0346)

CREATE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text, p_debts jsonb DEFAULT NULL, p_refund_id_currency bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
  v_old_total numeric; v_dsc_old numeric; v_dsc_new numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way, 'ds', p_debts, 'rc', p_refund_id_currency));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT total INTO v_old_total FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  -- REQUEST VALIDATION RULE (0193): each item an object with a whole-number line and a number quantity; before 0193 a line
  -- written as text failed with a raw error ("Something went wrong") instead of saying what is wrong
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
              WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(e ->> 'id_reservation_order', '') !~ '^[0-9]{1,18}$'
                 OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back, each with how many', 'reservation', p_id_reservation);
  END IF;
  -- the same line twice in one return is one return of the two together (0364): staff type the phone once
  -- per unit, and before 0364 the second entry found the line already cancelled, so the whole return was
  -- refused NOT_FOUND and nothing came back. Each quantity is checked on its own first, so a negative or
  -- wrongly written one cannot hide inside a sum; the added quantity is then checked in the loop below
  -- against what the line holds, so more than was sold still refuses and saves nothing.
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    PERFORM public.fn_check_quantity((it ->> 'quantity')::numeric, 'reservation_order', (it ->> 'id_reservation_order')::bigint);
    IF (it ->> 'quantity')::numeric <= 0 THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back, each with how many', 'reservation', p_id_reservation);
    END IF;
  END LOOP;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_reservation_order', line, 'quantity', qty) ORDER BY first_at)
    INTO p_items
    FROM (SELECT (e ->> 'id_reservation_order')::bigint AS line, SUM((e ->> 'quantity')::numeric) AS qty, MIN(ord) AS first_at
            FROM pg_catalog.jsonb_array_elements(p_items) WITH ORDINALITY AS t(e, ord)
           GROUP BY 1) m;
  PERFORM 1 FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id IN (
     SELECT ro.id_product FROM public.reservation_order ro
      WHERE ro.id_business = l.o_id_business AND ro.id_reservation = p_id_reservation AND ro.parent_order_id IS NULL
        AND ro.id IN (SELECT (e ->> 'id_reservation_order')::bigint FROM pg_catalog.jsonb_array_elements(p_items) e))
   ORDER BY p.id FOR UPDATE;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (its line and discount guards)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM public.fn_check_quantity(v_qty, 'reservation_order', v_line);   -- NUMBER LIMIT RULE (0144)
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  -- RETURN DISCOUNT RULE: a fixed discount was given for the items bought together, so it shrinks by the bill's share
  -- (at least 0.001, the table refuses 0; MONEY IS A NUMBER RULE, 0244); a bill that is now 0 keeps it, it is 0 either way. A percent discount already shrinks.
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.total > 0 AND r.total < v_old_total THEN
    SELECT value INTO v_dsc_old FROM public.reservation_discount
     WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'amount';
    IF FOUND THEN
      UPDATE public.reservation_discount
         SET value = GREATEST(pg_catalog.round(v_dsc_old * r.total / v_old_total, 3), 0.001)
       WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
      RETURNING value INTO v_dsc_new;
      SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  -- OPEN BILL RULE: a deposit is a payment. Giving back paid − final_total here would hand it out while the guest is still here.
  IF r.is_discharged THEN
    v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note, p_debts, p_refund_id_currency);
  ELSE
    v_back := pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0, 'refund_money', NULL);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note)
    || CASE WHEN v_dsc_new IS NOT NULL THEN pg_catalog.jsonb_build_object('discount',
         pg_catalog.jsonb_build_object('old_value', v_dsc_old, 'new_value', v_dsc_new)) ELSE '{}'::jsonb END, l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text, jsonb, bigint) TO authenticated;

-- send_order(p_request_key uuid, p_id_reservation bigint, p_lines jsonb) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   The waiter's "Send" button (SEND ORDER RULE): every item the waiter chose for one bill goes on the bill
--            in ONE transaction, each through the one sale logic (fn_place_order_line: price and cost from the
--            database, LINE PRICE RULE, FEFO / FIFO). All the items are saved together or none is, so the print worker
--            sees the whole order at once and prints one ticket per printer (PRINT TICKET RULE), never one per item.
-- INPUTS:    p_request_key the tap's key (REQUEST KEY RULE); the bill; p_lines = [{"id_product": the product,
--            "quantity": how many, "note": "no onion" (optional), "customer_number": which person at the table, to split
--            the bill later (optional)}], 1 to 1,000 items (INPUT SIZE RULE, 0112). Any other key in an item is never read (MINIMUM INPUT RULE).
-- OUTPUT:    {"id_reservation_order": [the parent line of each item, in the order sent]}
-- TABLES:    see fn_place_order_line; log (insert, one row per item)
-- LOCKS:     business lock and staff row (fn_staff_login), request_key, then the items in product-id order, each as
--            fn_place_order_line (the bill FOR UPDATE, then the product, its batches, its price), so the products of one
--            send are always locked in the same order (LOCK BEFORE READ RULE)
-- CHECKS:    permission 'take_orders'; a list of 1 to 1,000 items (INVALID_VALUE, INPUT SIZE RULE, 0112), each an object with a whole-number id_product, a
--            number quantity, a text note or none, a whole-number customer_number or none (INVALID_VALUE); each note
--            of at most 500 characters (INVALID_VALUE naming the first such dish, its product, as the other refusals do,
--            0195; INPUT SIZE RULE; the table holds it too, 0100); everything
--            fn_place_order_line checks, for every item. One refused item refuses the whole send: nothing is saved.
-- CALLED BY: order screens: the "Send" button (the items chosen before it stay on the tablet until it is tapped)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, INVALID_VALUE, and those of fn_place_order_line (NOT_FOUND,
--            BILL_CLOSED, NEGATIVE_VALUE, PRODUCT_UNAVAILABLE, PRICE_MISSING, COST_MISSING, INSUFFICIENT_STOCK)

CREATE FUNCTION public.send_order(p_request_key uuid, p_id_reservation bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; it record; v_line bigint; v_ids bigint[]; v_bad record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'send_order',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- REQUEST VALIDATION RULE: the shape of every item first, so a bad item gives a clear code, not a cast error
  IF p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' THEN   -- alone first: the checks below need a list
    PERFORM public.fn_raise('INVALID_VALUE', 'send at least one item, each with a product and a quantity', 'reservation', p_id_reservation);
  END IF;
  -- INPUT SIZE RULE (0112): at most 1,000 different items in one send, because it holds the business lock while it saves:
  -- one huge send would freeze every other tablet of the shop. A quantity is never limited (60 colas are one item).
  IF pg_catalog.jsonb_array_length(p_lines) > 1000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'One order can have at most 1,000 different items. Send the rest as a second order.',
      'reservation', p_id_reservation);
  END IF;
  IF pg_catalog.jsonb_array_length(p_lines) = 0
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x
                 WHERE pg_catalog.jsonb_typeof(x) <> 'object'
                    OR COALESCE(x ->> 'id_product', '') !~ '^[0-9]{1,18}$'
                    OR pg_catalog.jsonb_typeof(x -> 'quantity') IS DISTINCT FROM 'number'
                    OR COALESCE(pg_catalog.jsonb_typeof(x -> 'note'), 'null') NOT IN ('string', 'null')
                    OR COALESCE(x ->> 'customer_number', '0') !~ '^-?[0-9]{1,9}$') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'send at least one item, each with a product and a quantity', 'reservation', p_id_reservation);
  END IF;
  -- INPUT SIZE RULE (0099): a line's note goes on the kitchen ticket, so it has the same limit as an app order's note.
  -- The refusal names the first such dish (its product), as the other refusals do, so the tablet can point to it (0195).
  SELECT e.n, (e.x ->> 'id_product')::bigint AS id_product INTO v_bad
    FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY AS e(x, n)
   WHERE pg_catalog.char_length(e.x ->> 'note') > 500 ORDER BY e.n LIMIT 1;
  IF FOUND THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('a note has at most 500 characters (item %s, product %s)', v_bad.n, v_bad.id_product),
      'product', v_bad.id_product);
  END IF;
  v_ids := pg_catalog.array_fill(NULL::bigint, ARRAY[pg_catalog.jsonb_array_length(p_lines)]);
  -- product-id order: the products of one send are locked in the same order every time (LOCK BEFORE READ RULE)
  FOR it IN SELECT x, n FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY AS e(x, n)
             ORDER BY (x ->> 'id_product')::bigint, n LOOP
    v_line := public.fn_place_order_line(l.o_id_business, l.o_id_staff, p_id_reservation, (it.x ->> 'id_product')::bigint,
      (it.x ->> 'quantity')::numeric, it.x ->> 'note', (it.x ->> 'customer_number')::integer, NULL, NULL, NULL);
    PERFORM public.fn_log(l.o_id_business, 'reservation_order', v_line, 'insert',
      pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'id_product', (it.x ->> 'id_product')::bigint,
        'quantity', (it.x ->> 'quantity')::numeric), l.o_id_staff, NULL);
    v_ids[it.n] := v_line;
  END LOOP;
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation_order', pg_catalog.to_jsonb(v_ids)));
END
$$;
ALTER FUNCTION public.send_order(uuid, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.send_order(uuid, bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.send_order(uuid, bigint, jsonb) TO authenticated;

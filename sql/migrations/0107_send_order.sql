-- 0107_send_order
--
-- RUNS ON: both
-- WHAT:    The waiter's "Send" button (SEND ORDER RULE): send_order puts every item the waiter chose for one bill on it in
--          one transaction, each through the one sale logic (fn_place_order_line), and saves nothing when one item is
--          refused. place_order_line (one item per call) is dropped, as open_bill's old form was in 0106, so no app
--          can send items one by one any more. No table changes. Safe to drop now: no shop runs yet.
-- WHY:     Owner's decision, 2026-11-25. Each item was its own transaction, so the print worker could see the chicken
--          before the beef and drink existed and print it alone. Example: a waiter adds chicken, beef and a cola for
--          table 5; the kitchen got three tickets, one per item. Now the three lines appear at once and the kitchen
--          gets one ticket and the bar one (PRINT TICKET RULE).
-- MATCHES: sql/rpc/send_order.sql; sql/RULES.md SEND ORDER RULE, PRINT TICKET RULE

DROP FUNCTION public.place_order_line(uuid, bigint, bigint, numeric, text, integer);

-- rpc/send_order.sql
CREATE FUNCTION public.send_order(p_request_key uuid, p_id_reservation bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; it record; v_line bigint; v_ids bigint[];
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_orders');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'send_order',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- REQUEST VALIDATION RULE: the shape of every item first, so a bad item gives a clear code, not a cast error
  IF p_lines IS NULL OR pg_catalog.jsonb_typeof(p_lines) <> 'array' THEN   -- alone first: the checks below need a list
    PERFORM public.fn_raise('INVALID_VALUE', 'send at least one item, each with a product and a quantity', 'reservation', p_id_reservation);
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
  -- INPUT SIZE RULE (0099): a line's note goes on the kitchen ticket, so it has the same limit as an app order's note
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_lines) x WHERE pg_catalog.char_length(x ->> 'note') > 500) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a note has at most 500 characters', 'reservation', p_id_reservation);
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

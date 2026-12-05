-- 0223_answer_each_waiting_dish
--
-- RUNS ON: cloud
-- WHAT:    approve_online_order_cloud answers the dishes of an order still waiting, even when others of the same order were
--          answered already; an accepted takeaway or delivery dish joins the bill the order's accepted dishes are on.
-- WHY:     Before, one dish answered made the rest unanswerable ("handled already"), and they waited 30 minutes to expire.
--          Example: the shop PC put Sara's grill on the bill and told the cloud, then restarted before it told the salad;
--          no tablet could accept or refuse the salad.
-- SAFE:    The same function and inputs; an order with every dish waiting is answered exactly as before.
-- MATCHES: sql/rpc/approve_online_order_cloud.sql

-- rpc/approve_online_order_cloud.sql
CREATE OR REPLACE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_wait bigint[];
  v_bill bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM public.fn_require_subscription(l.o_id_business);   -- SUBSCRIPTION RULE: no online orders without paid time (0114)
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  -- 0223: only the lines still waiting are answered; before, one line answered already made the rest unanswerable
  SELECT pg_catalog.array_agg(id ORDER BY id) INTO v_wait FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND order_group = p_order_group AND status = 'pending' AND NOT (is_gift_wish AND id_customer_gifter IS NULL);
  IF v_wait IS NULL THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'this order was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  -- REQUEST VALIDATION RULE (0192): the unticked lines are a list of {id, reason}, each a line of THIS order. Before 0192 an
  -- id from another order was ignored, so the line the waiter meant to refuse was approved and billed. Two checks: the
  -- second needs a list.
  IF p_rejected IS NOT NULL AND pg_catalog.jsonb_typeof(p_rejected) <> 'array' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the unticked items are a list', 'reservation_order_pending', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
              WHERE pg_catalog.jsonb_typeof(x) <> 'object' OR COALESCE(x ->> 'id', '') !~ '^[0-9]{1,18}$'
                 OR COALESCE(pg_catalog.jsonb_typeof(x -> 'reason'), 'null') NOT IN ('string', 'null')
                 OR NOT EXISTS (SELECT 1 FROM public.reservation_order_pending p WHERE p.id_business = l.o_id_business
                                   AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an unticked item is not in this order', 'reservation_order_pending', NULL);
  END IF;
  SELECT pg_catalog.array_agg((x ->> 'id')::bigint) INTO v_rej FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x;
  IF NOT (COALESCE(v_rej, '{}') <@ v_wait) THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'an unticked item was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND id = v_wait[1];
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note,
           'price_shown', price_shown) ORDER BY id)
    INTO v_lines FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND id = ANY (v_wait) AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  -- 0223: the bill the order's accepted dishes are on, so a takeaway or delivery order stays one order in the customer's app
  SELECT ro.id_reservation INTO v_bill FROM public.reservation_order ro
    JOIN public.reservation_order_pending p ON p.id_business = ro.id_business AND p.id = ro.id_reservation_order_pending
   WHERE ro.id_business = l.o_id_business AND p.order_group = p_order_group AND p.status = 'approved' AND NOT ro.is_deleted
   ORDER BY ro.id LIMIT 1;
  IF v_lines IS NOT NULL THEN
    IF f.is_gift_wish THEN
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, 'on_site', f.id_customer_gifter, f.id_reservation_gifter,
        NULL, NULL, f.id_reservation);
    ELSE
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, f.order_type, f.id_customer, COALESCE(f.id_reservation, v_bill),
        f.delivery_phone, f.delivery_address, NULL);
    END IF;
    UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = ANY (v_wait) AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  END IF;
  UPDATE public.reservation_order_pending p SET status = 'rejected', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(),
         rejected_reason = x ->> 'reason', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
   WHERE p.id_business = l.o_id_business AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint;
  RETURN v_res || pg_catalog.jsonb_build_object('rejected', pg_catalog.to_jsonb(COALESCE(v_rej, '{}')));
END
$$;
ALTER FUNCTION public.approve_online_order_cloud(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) TO authenticated;

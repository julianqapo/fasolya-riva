-- approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]') RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cloud mode: staff approve one whole app order in ONE transaction (WHO MAY CALL IT): lock this business's waiting rows
--            of the order, put the approved ones on one bill (approve_online_order, with the rows' own values), mark them
--            approved and the unticked ones rejected with their reason. If every line is unticked it only rejects.
-- INPUTS:    the order's group; [{id, reason}] the lines staff unticked
-- OUTPUT:    {"id_reservation": bill or null, "approved": […], "rejected": […]}
-- TABLES:    reservation_order_pending (lock, update), and those of approve_online_order
-- LOCKS:     business lock and staff row; the order's pending rows FOR UPDATE in id order
-- CHECKS:    permission 'online_orders'; paid time left (SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE); the order is this business's and every line still waiting (ORDER_NOT_PENDING); a gift wish
--            has a gifter (ORDER_NOT_PENDING); the unticked lines a list of {id, reason}, each a line of this order
--            (INVALID_VALUE, 0192); a reason for each rejected line (NOTE_REQUIRED)
-- CALLED BY: online orders page (cloud mode)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, SUBSCRIPTION_EXPIRED, ORDER_NOT_PENDING, INVALID_VALUE, NOTE_REQUIRED, and those of approve_online_order

CREATE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_n integer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM public.fn_require_subscription(l.o_id_business);   -- SUBSCRIPTION RULE: no online orders without paid time (0114)
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 OR EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group
       AND (status <> 'pending' OR (is_gift_wish AND id_customer_gifter IS NULL))) THEN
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
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id LIMIT 1;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note,
           'price_shown', price_shown) ORDER BY id)
    INTO v_lines FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  IF v_lines IS NOT NULL THEN
    IF f.is_gift_wish THEN
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, 'on_site', f.id_customer_gifter, f.id_reservation_gifter,
        NULL, NULL, f.id_reservation);
    ELSE
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, f.order_type, f.id_customer, f.id_reservation,
        f.delivery_phone, f.delivery_address, NULL);
    END IF;
    UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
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

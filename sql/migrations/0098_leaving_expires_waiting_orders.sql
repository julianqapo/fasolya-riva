-- 0098_leaving_expires_waiting_orders
--
-- RUNS ON: cloud
-- WHAT:    LEAVING RULE: when a customer's join ends (Leave table, joining another table, account deletion), their app
--          orders still waiting on that bill expire, like their open gift wish already did. An order already on the bill
--          (approved on the shop PC, the cloud not told yet) stays pending, so closing the bill still marks it approved.
-- WHY:     a waiting order stayed on the table's bill after its customer left, and staff could approve it there. Example:
--          Sara orders 3 dishes (45,000) at table 5, taps Leave table and goes home; a waiter approves them and her
--          friends at table 5 pay for food nobody there ordered.
-- MATCHES: sql/rpc/fn_discharge_join_row.sql; sql/RULES.md LEAVING RULE

-- rpc/fn_discharge_join_row.sql
CREATE OR REPLACE FUNCTION public.fn_discharge_join_row(p_id_business bigint, p_id_join_table bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint;
BEGIN
  UPDATE public.join_table SET is_discharged = true, discharged_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_join_table AND NOT is_discharged
   RETURNING id_customer, id_reservation INTO v_me, v_bill;
  IF v_me IS NULL THEN RETURN; END IF;
  DELETE FROM public.customer_chat_message m USING public.customer_chat c
   WHERE m.id_business = p_id_business AND c.id_business = m.id_business AND c.id = m.id_customer_chat
     AND v_me IN (c.id_customer_requester, c.id_customer_receiver);
  DELETE FROM public.customer_chat WHERE id_business = p_id_business AND v_me IN (id_customer_requester, id_customer_receiver);
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_customer = v_me AND id_reservation = v_bill
     AND is_gift_wish AND status = 'pending' AND id_customer_gifter IS NULL;
  -- LEAVING RULE (0098): their table orders still waiting expire, so staff cannot approve them onto a table they left.
  -- An order already on the bill (approved on the shop PC, the cloud not told yet) is left pending: when the bill closes,
  -- fn_discharge_join_tables marks it approved; otherwise the APPROVAL CHECK finds it.
  UPDATE public.reservation_order_pending p SET status = 'expired', updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_customer = v_me AND p.id_reservation = v_bill
     AND NOT p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
END
$$;
ALTER FUNCTION public.fn_discharge_join_row(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_row(bigint, bigint) FROM PUBLIC;

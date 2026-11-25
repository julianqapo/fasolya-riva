-- 0103_gifter_leaving_reopens_gift
--
-- RUNS ON: cloud
-- WHAT:    GIFT WISH RULE, LEAVING RULE: when a gifter's join ends (Leave table, another table, account deletion), the wishes
--          they gifted from that bill that staff have not approved yet go back to open (gifter cleared), exactly as when
--          the gifter's bill closes. A gift already on the bill (approved on the shop PC, the cloud not told yet) is left.
-- WHY:     the gift stayed on the table the gifter had left, and approving it billed that table. Example: Omar at table 6
--          gifts Sara's dessert (15,000), taps Leave table and goes home; a waiter approves it and Omar's friends at table
--          6 pay for a gift they never gave.
-- MATCHES: sql/rpc/fn_discharge_join_row.sql; sql/RULES.md LEAVING RULE, GIFT WISH RULE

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
  -- GIFT WISH RULE (0103): a gift they made from this bill, not approved yet, goes back to open for someone else. One already
  -- on the bill (approved on the shop PC, the cloud not told yet) is left as it is.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_customer_gifter = v_me AND p.id_reservation_gifter = v_bill
     AND p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
END
$$;
ALTER FUNCTION public.fn_discharge_join_row(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_row(bigint, bigint) FROM PUBLIC;

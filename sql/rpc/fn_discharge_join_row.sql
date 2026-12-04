-- fn_discharge_join_row(p_id_business bigint, p_id_join_table bigint) RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   The ONE place a join ends (LEAVING RULE): marks it left, deletes every chat of this customer at this business
--            for both people (messages first), expires their open gift wish nobody gifted yet, and expires their app
--            orders still waiting on that bill and not on it yet (0098): someone who left does not order for the table;
--            and gives back the wishes they gifted from that bill that staff have not approved yet (0103): open again, as
--            when the gifter's bill closes, so the table they left does not pay for them.
--            "On the bill" means a line not cancelled (0219): one taken off was never served.
-- INPUTS:    the business and the join
-- OUTPUT:    nothing
-- TABLES:    join_table (update), customer_chat, customer_chat_message (delete), reservation_order_pending (update)
-- LOCKS:     the join row by compare-and-set (… AND NOT is_discharged); waiting orders by compare-and-set (status = 'pending'),
--            so an approval at the same moment either wins (approved) or finds the row expired (ORDER_NOT_PENDING)
-- CHECKS:    none: a join already ended changes nothing
-- CALLED BY: leave_table, join_reservation, fn_discharge_join_tables, delete_customer_account
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    none

CREATE FUNCTION public.fn_discharge_join_row(p_id_business bigint, p_id_join_table bigint)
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
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
  -- GIFT WISH RULE (0103): a gift they made from this bill, not approved yet, goes back to open for someone else. One already
  -- on the bill (approved on the shop PC, the cloud not told yet) is left as it is.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_customer_gifter = v_me AND p.id_reservation_gifter = v_bill
     AND p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
END
$$;
ALTER FUNCTION public.fn_discharge_join_row(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_row(bigint, bigint) FROM PUBLIC;

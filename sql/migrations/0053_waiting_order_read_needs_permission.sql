-- 0053_waiting_order_read_needs_permission
--
-- RUNS ON: cloud
-- WHAT:    The staff read policy of reservation_order_pending (app orders waiting for staff, with a delivery's phone and
--          address) needs the online_orders permission, or the owner (DELIVERY READ RULE). Gift wishes stay hidden from
--          staff until someone gifts them, as before.
-- WHY:     Owner's decision, 2026-11-22: the same as 0052 for the orders still waiting. Example: the dishwasher read the
--          phone and address of every delivery order sent from the app, approved or not.
-- MATCHES: sql/tables/reservation_order_pending.sql; sql/RULES.md DELIVERY READ RULE

ALTER POLICY reservation_order_pending_staff_read ON public.reservation_order_pending
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['online_orders'])) AND (NOT is_gift_wish OR id_customer_gifter IS NOT NULL));

-- 0052_delivery_read_needs_permission
--
-- RUNS ON: both
-- WHAT:    The staff read policy of customer_order_tracking (delivery and takeaway orders, with the customer's phone and
--          address) needs the online_orders permission, or the owner (DELIVERY READ RULE). 0053 does the same for
--          reservation_order_pending on the cloud.
-- WHY:     Owner's decision, 2026-11-22. Before, every active staff member read every delivery's phone and home address.
--          Example: a dishwasher with a login and no permission read "Noor, 0750 555 1234, Ankawa, street 20, house 14"
--          for every delivery the restaurant ever made. Found by the attack plan, round 2 (G5).
-- MATCHES: sql/tables/customer_order_tracking.sql; sql/RULES.md DELIVERY READ RULE

ALTER POLICY customer_order_tracking_staff_read ON public.customer_order_tracking
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['online_orders'])));

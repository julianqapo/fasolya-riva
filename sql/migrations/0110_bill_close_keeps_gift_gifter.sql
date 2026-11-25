-- 0110_bill_close_keeps_gift_gifter
--
-- RUNS ON: cloud
-- WHAT:    GIFT WISH RULE, BILL CLOSED CLEANUP RULE: when a bill closes, a gift already on the gifter's bill (approved on the
--          shop PC, the cloud not told yet) keeps its gifter. Closing the gifter's bill marks it approved with its gifter (the
--          gifter was cleared first, so it ended approved with nobody as the gifter); closing the wisher's bill first leaves it
--          pending until the gifter's bill closes (it was expired, although the gifter's table had paid for it).
-- WHY:     Review 2026-11-25, finding 3 (owner's OK). Example: Omar at table 6 gifts Sara's 15,000 dessert, a waiter approves
--          it on the shop PC; table 6 pays and closes; the cloud showed the gift approved with no gifter. Or Sara's table closes
--          first: the gift was expired while table 6 still paid for it. Same check as 0103 and 0108.
-- MATCHES: sql/rpc/fn_discharge_join_tables.sql; sql/RULES.md GIFT WISH RULE

-- rpc/fn_discharge_join_tables.sql
CREATE OR REPLACE FUNCTION public.fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j record;
BEGIN
  FOR j IN SELECT id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(p_id_business, j.id);
  END LOOP;
  -- wishes this bill gifted, not approved yet: open again for someone else. One already on this bill (approved on the shop
  -- PC, the cloud not told yet) keeps its gifter, and the step below marks it approved (GIFT WISH RULE, 0110)
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation_gifter = p_id_reservation AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
  -- wishes of this bill (the wisher left): expired, gifter cleared. One already on the gifter's bill is left pending with its
  -- gifter: the gifter's table pays for it, and it is approved when that bill closes (0110)
  UPDATE public.reservation_order_pending p SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation = p_id_reservation AND p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id);
  -- app orders already on this bill (approved locally, the cloud never heard it): approved
  UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at, updated_at = pg_catalog.now()
    FROM public.reservation_order ro
   WHERE p.id_business = p_id_business AND p.status = 'pending' AND ro.id_business = p.id_business
     AND ro.id_reservation_order_pending = p.id AND ro.id_reservation = p_id_reservation AND ro.id_staff IS NOT NULL;
  -- app orders still waiting on this bill and never put on it: expired ("Not served: the bill was closed first")
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND status = 'pending' AND NOT is_gift_wish;
END
$$;
ALTER FUNCTION public.fn_discharge_join_tables(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_tables(bigint, bigint) FROM PUBLIC;

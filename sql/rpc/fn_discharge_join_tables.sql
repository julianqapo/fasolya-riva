-- fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint) RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   Cleans the cloud-only rows of a bill the moment it is saved closed on the cloud, in both modes (BILL CLOSED
--            CLEANUP RULE): ends every open join of it (fn_discharge_join_row), reopens wishes this bill had gifted
--            but staff had not approved, expires wishes whose wisher's bill closed, and settles the app orders still
--            waiting on it (BILL CLOSED, ORDERS WAITING): already on the bill → approved, otherwise → expired.
--            A gift already on the gifter's bill keeps its gifter in both wish steps (0110): closing the gifter's bill
--            marks it approved with its gifter; closing the wisher's bill first leaves it waiting for the gifter's bill.
--            "On the bill" means a line not cancelled (0219): one taken off was never served. Its debt requests end
--            (0235): the one its debt was made from is 'used', the others 'closed', their shared phone erased.
--            Repeatable without harm.
-- INPUTS:    the business and the closed bill
-- OUTPUT:    nothing
-- TABLES:    customer (lock), join_table, reservation_order_pending (update), reservation_order (read), chats (delete),
--            debt_request (update), reservation_transaction (read)
-- LOCKS:     the customer rows of everyone seated at this bill FOR UPDATE, smallest id first, before anything else (0111;
--            held while the bill is held, the one exception in LOCK BEFORE READ RULE); each pending row by compare-and-set
--            (… AND status = 'pending')
-- CHECKS:    none
-- CALLED BY: triggers/fn_reservation_discharge_joins.sql
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    none

CREATE FUNCTION public.fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j record;
BEGIN
  -- LOCK BEFORE READ (0111): the accounts of everyone at this table first, smallest id first, before any seat or chat is
  -- touched. A scan elsewhere holds its own account while it ends its seat here and deletes its chats here; taking the
  -- accounts first makes this close wait for that scan instead of holding a chat it needs (a deadlock, 40P01).
  PERFORM 1 FROM public.customer c WHERE c.id IN (SELECT j2.id_customer FROM public.join_table j2
     WHERE j2.id_business = p_id_business AND j2.id_reservation = p_id_reservation AND NOT j2.is_discharged)
   ORDER BY c.id FOR UPDATE;
  FOR j IN SELECT id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(p_id_business, j.id);
  END LOOP;
  -- wishes this bill gifted, not approved yet: open again for someone else. One already on this bill (approved on the shop
  -- PC, the cloud not told yet) keeps its gifter, and the step below marks it approved (GIFT WISH RULE, 0110)
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation_gifter = p_id_reservation AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
  -- wishes of this bill (the wisher left): expired, gifter cleared. One already on the gifter's bill is left pending with its
  -- gifter: the gifter's table pays for it, and it is approved when that bill closes (0110)
  UPDATE public.reservation_order_pending p SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation = p_id_reservation AND p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
  -- app orders already on this bill (approved locally, the cloud never heard it): approved
  UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at, updated_at = pg_catalog.now()
    FROM public.reservation_order ro
   WHERE p.id_business = p_id_business AND p.status = 'pending' AND ro.id_business = p.id_business
     AND ro.id_reservation_order_pending = p.id AND ro.id_reservation = p_id_reservation AND ro.id_staff IS NOT NULL
     AND NOT ro.is_deleted;
  -- app orders still waiting on this bill and never put on it: expired ("Not served: the bill was closed first")
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND status = 'pending' AND NOT is_gift_wish;
  -- DEBT CONFIRMED FIRST RULE (0235): the bill's debt requests end. The one its debt was made from is 'used' (also one staff
  -- had removed or that closed meanwhile, when a hybrid shop PC closed the bill with it before the cloud heard: the customer
  -- confirmed it); the others are 'closed', and a phone shared for a debt that was never made is erased
  UPDATE public.debt_request d SET status = 'used', ended_at = COALESCE(d.ended_at, pg_catalog.now())
    FROM public.join_table jt
   WHERE d.id_business = p_id_business AND jt.id_business = d.id_business AND jt.id = d.id_join_table AND jt.id_reservation = p_id_reservation
     AND d.status IN ('confirmed', 'removed', 'closed') AND d.confirmed_at IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.reservation_transaction rt WHERE rt.id_business = d.id_business AND rt.id_debt_request = d.id);
  UPDATE public.debt_request d SET status = 'closed', ended_at = pg_catalog.now(), name = NULL, phone_number = NULL
    FROM public.join_table jt
   WHERE d.id_business = p_id_business AND jt.id_business = d.id_business AND jt.id = d.id_join_table AND jt.id_reservation = p_id_reservation
     AND d.status IN ('pending', 'confirmed');
END
$$;
ALTER FUNCTION public.fn_discharge_join_tables(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_tables(bigint, bigint) FROM PUBLIC;

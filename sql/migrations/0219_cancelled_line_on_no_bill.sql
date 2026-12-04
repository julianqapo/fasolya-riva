-- 0219_cancelled_line_on_no_bill
--
-- RUNS ON: cloud
-- WHAT:    The cloud counts an app order as "already on a bill" only by a line not cancelled, in the four places that ask:
--          a bill closing (fn_discharge_join_tables), a customer leaving (fn_discharge_join_row), an account deleted
--          (delete_customer_account) and the move back to the cloud (switch_step) (ORDER SENT AGAIN RULE, 0218).
-- WHY:     An order the customer cancelled, that was taken off the bill and sent again, waits for staff while its cancelled line
--          is still there. Example: Ali's tea at table 5 is such an order; the cashier closes the table before anyone accepts
--          it, and his app said "Approved" for a tea nobody made. Now it says the bill was closed first.
-- SAFE:    Function bodies only; they refuse nothing. What was approved and is still on a bill is settled as before.
-- MATCHES: sql/rpc/fn_discharge_join_tables.sql, sql/rpc/fn_discharge_join_row.sql, sql/rpc/delete_customer_account.sql, sql/rpc/switch_step.sql

-- rpc/fn_discharge_join_tables.sql
CREATE OR REPLACE FUNCTION public.fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint)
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
END
$$;
ALTER FUNCTION public.fn_discharge_join_tables(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_tables(bigint, bigint) FROM PUBLIC;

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

-- rpc/delete_customer_account.sql
CREATE OR REPLACE FUNCTION public.delete_customer_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  -- FINISHED ORDER (0102): its step is finished AND its bill is closed. Why: staff mark a delivery delivered before the
  -- cashier closes the bill; deleting in between erased the phone and address of a customer who still owed it.
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_customer = v_me
               AND (t.status IS NULL OR t.status NOT IN ('delivered', 'picked_up', 'cancelled')
                    OR EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation
                                 AND NOT r.is_discharged))) THEN
    PERFORM public.fn_raise('ORDER_ACTIVE', 'You have an order in progress. You can delete your account once it is finished.', NULL, NULL);
  END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NULL;
  -- a wish someone already gifted expires too: a deleted account receives nothing, and the gifter is not charged
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL,
         updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL;
  -- GIFT WISH RULE (0108): a gift they made, not on a bill yet, goes back to open. One already on a bill (approved on the
  -- shop PC, the cloud not told yet) keeps its gifter, as in fn_discharge_join_row (0103): cleared, someone else could gift
  -- it again while the gifter's table pays for it.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_customer_gifter = v_me AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);   -- 0219: a line taken off is on no bill
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me;   -- BUSINESS DIRECTORY RULE (0119)
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, photo_choice = 'none', photo_path = NULL,
         is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

-- rpc/switch_step.sql
CREATE OR REPLACE FUNCTION public.switch_step(p_step text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_req text;
BEGIN
  SELECT switch_requested_to INTO v_req FROM public.business_sync WHERE id_business = v_biz;
  IF p_step = 'freeze_for_hybrid' AND v_req = 'hybrid' THEN
    UPDATE public.business SET sync_type = 'hybrid' WHERE id = v_biz;
    UPDATE public.business_sync SET last_applied_queue_id = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  -- step 3 only after step 2 froze the cloud (sync_type is already 'hybrid'): never two places taking writes at once
  ELSIF p_step = 'hybrid_started' AND v_req = 'hybrid' AND (SELECT sync_type FROM public.business WHERE id = v_biz) = 'hybrid' THEN
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSIF p_step = 'finish_to_cloud' AND v_req = 'cloud' THEN
    -- SYNC BARRIER step 4a (0142): the shared cloud counters go past this business's ids before the cloud writes for it
    PERFORM public.fn_move_cloud_counters(v_biz);
    -- APPROVAL CHECK, last time (0078): from now on set_pending_order_status refuses this business, so a line approved on the
    -- local server whose step 2 never reached the cloud is finished here, from the line itself (synced and compared by the
    -- barrier); otherwise the order would expire while it is on a bill
    UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at,
           updated_at = pg_catalog.now()
      FROM public.reservation_order ro
     WHERE p.id_business = v_biz AND p.status = 'pending'
       AND ro.id_business = v_biz AND ro.id_reservation_order_pending = p.id AND NOT ro.is_deleted;   -- 0219: a line taken off is on no bill
    UPDATE public.business SET sync_type = 'cloud' WHERE id = v_biz;
    UPDATE public.business_sync SET switch_requested_to = NULL, updated_at = pg_catalog.now() WHERE id_business = v_biz;
  ELSE
    PERFORM public.fn_raise('INVALID_VALUE', 'this step does not match the switch in progress', 'business_sync', v_biz);
  END IF;
  RETURN pg_catalog.jsonb_build_object('sync_type', (SELECT sync_type FROM public.business WHERE id = v_biz));
END
$$;
ALTER FUNCTION public.switch_step(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.switch_step(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.switch_step(text) TO authenticated;

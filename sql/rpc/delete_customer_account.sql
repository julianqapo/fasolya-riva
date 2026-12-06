-- delete_customer_account() RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer deletes their account (CUSTOMER ACCOUNT DELETION RULE): personal data erased everywhere it is theirs,
--            money history kept. Refused while a delivery or takeaway order is not finished. The Supabase login itself is
--            deleted by the cloud API right after this succeeds, only when the answer says delete_login: true. It is false
--            when the login's email owns a business (ONE LOGIN TWO APPS RULE, 0080): that login also opens the business app. Each business erases its own delivery records later
--            (list_deleted_customers, erase_customer_delivery_data).
-- INPUTS:    none
-- OUTPUT:    {"deleted": true, "delete_login": true | false}
-- TABLES:    customer (lock, update), customer_contact, customer_location, customer_favourite_business, customer_block,
--            customer_push_subscription (delete),
--            join_table and chats (fn_discharge_join_row), reservation_order_pending (update), customer_order_tracking, business (read)
-- LOCKS:     the caller's customer row FOR UPDATE (the same lock request_chat and block_customer take)
-- CHECKS:    an account (NOT_FOUND); no unfinished order: every delivery / takeaway delivered, picked up or cancelled
--            AND its bill closed (ORDER_ACTIVE, 0102)
-- CALLED BY: customer settings, through the cloud API
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, ORDER_ACTIVE

CREATE FUNCTION public.delete_customer_account()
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
  -- DEBT CONFIRMED FIRST RULE (0235): a debt asked and not made yet is never made now (nobody could be called about it), and
  -- the name and phone they shared are erased; a debt already made keeps its row on the business's books
  UPDATE public.debt_request d SET status = CASE WHEN d.status IN ('pending', 'confirmed') THEN 'closed' ELSE d.status END,
         ended_at = COALESCE(d.ended_at, pg_catalog.now()), name = NULL, phone_number = NULL
    FROM public.join_table j
   WHERE j.id_business = d.id_business AND j.id = d.id_join_table AND j.id_customer = v_me
     AND (d.status IN ('pending', 'confirmed') OR d.name IS NOT NULL OR d.phone_number IS NOT NULL);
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

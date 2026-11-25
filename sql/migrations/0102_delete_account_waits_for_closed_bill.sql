-- 0102_delete_account_waits_for_closed_bill
--
-- RUNS ON: cloud
-- WHAT:    CUSTOMER ACCOUNT DELETION RULE step 0: delete_customer_account refuses (ORDER_ACTIVE) while any delivery or
--          takeaway order of the customer is not finished, and "finished" now also needs its bill closed. The two lists of
--          deleted customers to erase (list_deleted_customers for the shop PC, run_cloud_hourly_jobs for cloud mode) use
--          the same meaning as erase_customer_delivery_data (0101).
-- WHY:     the step alone let a customer delete the account between "delivered" and the bill being paid. Example: Noor's
--          30,000 delivery is marked delivered, the driver forgot the cash, Noor deletes her account, and the restaurant
--          loses her phone and address while she still owes 30,000.
-- MATCHES: sql/rpc/delete_customer_account.sql, sql/rpc/list_deleted_customers.sql, sql/rpc/run_cloud_hourly_jobs.sql;
--          sql/RULES.md CUSTOMER ACCOUNT DELETION RULE

-- rpc/delete_customer_account.sql

-- rpc/list_deleted_customers.sql

-- rpc/run_cloud_hourly_jobs.sql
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
  UPDATE public.reservation_order_pending SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE id_customer_gifter = v_me AND status = 'pending';
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, theme_id = NULL, is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

-- rpc/list_deleted_customers.sql
CREATE OR REPLACE FUNCTION public.list_deleted_customers(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF p_id_business IS DISTINCT FROM v_biz THEN PERFORM public.fn_raise('NOT_FOUND', 'business not found', 'business', p_id_business); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(DISTINCT t.id_customer) FROM public.customer_order_tracking t
    JOIN public.customer c ON c.id = t.id_customer AND c.is_deleted
   WHERE t.id_business = v_biz AND t.status IN ('delivered', 'picked_up', 'cancelled')
     AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
     AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)
     AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation AND r.is_discharged)), '[]'::jsonb);   -- bill closed (0102)
END
$$;
ALTER FUNCTION public.list_deleted_customers(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_deleted_customers(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_deleted_customers(bigint) TO authenticated;

-- rpc/run_cloud_hourly_jobs.sql
CREATE OR REPLACE PROCEDURE public.run_cloud_hourly_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; c record;
BEGIN
  -- OWNER EMAIL CHANGE RULE: a request not confirmed within its hour shows 'expired' (confirm_email_change already
  -- refuses it after expires_at; this keeps the status true)
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE status = 'pending' AND expires_at <= pg_catalog.now();
  COMMIT;
  -- CUSTOMER ACCOUNT DELETION RULE step 2, cloud mode: each cloud-mode business erases its own delivery records of
  -- deleted customers, one business at a time, each erase in its own transaction
  FOR b IN SELECT id FROM public.business WHERE sync_type = 'cloud' AND closed_at IS NULL ORDER BY id LOOP
    FOR c IN SELECT DISTINCT t.id_customer FROM public.customer_order_tracking t JOIN public.customer cu ON cu.id = t.id_customer AND cu.is_deleted
              WHERE t.id_business = b.id AND t.status IN ('delivered', 'picked_up', 'cancelled')
                AND (t.delivery_phone IS DISTINCT FROM '[erased]' OR t.delivery_address IS DISTINCT FROM '[erased]')
                AND (t.delivery_phone IS NOT NULL OR t.delivery_address IS NOT NULL)
     AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation AND r.is_discharged) LOOP   -- bill closed (0102)
      PERFORM public.erase_customer_delivery_data(b.id, c.id_customer);
      COMMIT;
    END LOOP;
  END LOOP;
END
$$;
ALTER PROCEDURE public.run_cloud_hourly_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_cloud_hourly_jobs() FROM PUBLIC;

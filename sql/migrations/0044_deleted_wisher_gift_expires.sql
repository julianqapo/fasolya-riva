-- 0044_deleted_wisher_gift_expires
--
-- RUNS ON: cloud
-- WHAT:    delete_customer_account also expires the caller's gift wishes that someone already gifted but staff have not
--          approved yet, and clears their gifter fields.
-- WHY:     CUSTOMER ACCOUNT DELETION RULE (owner, 2026-11-22): a deleted account receives nothing. Example: Sara wishes for
--          a dessert, Omar gifts it, Sara deletes her account; staff could still approve it, charge Omar and serve the
--          dessert to an empty seat.
-- MATCHES: sql/rpc/delete_customer_account.sql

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
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking WHERE id_customer = v_me
               AND (status IS NULL OR status NOT IN ('delivered', 'picked_up', 'cancelled'))) THEN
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
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;

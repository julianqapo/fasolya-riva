-- erase_customer_delivery_data(p_id_business bigint, p_id_customer uuid) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   CUSTOMER ACCOUNT DELETION RULE step 3: replaces the phone and address of a deleted customer's FINISHED delivery records
--            of one business with '[erased]' (the delivery CHECK stays true). A system change: Log row with no actor.
-- INPUTS:    the business; the deleted customer
-- OUTPUT:    {"erased": number of records}
-- TABLES:    customer_order_tracking (lock, update), log
-- LOCKS:     the business lock (fn_block_on_lockdown); each tracking row FOR UPDATE
-- CHECKS:    only finished orders: delivered, picked up or cancelled, and their bill closed (0101)
-- CALLED BY: the local server program (hybrid, shop-pc/server/src/database/hourly.ts) or the cloud's hourly job (cloud mode), after list_deleted_customers
-- ACCESS:    SECURITY DEFINER (0128), granted only to fasolya_local_server, never to logins. SET search_path = ''.
--            Why its own rights: the shop PC's role may not write any table itself (WRITE-FLOW RULE); with the caller's
--            rights every call from it was refused (permission denied).
-- ERRORS:    those of fn_block_on_lockdown

CREATE FUNCTION public.erase_customer_delivery_data(p_id_business bigint, p_id_customer uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE t record; v_n integer := 0;
BEGIN
  PERFORM public.fn_block_on_lockdown(p_id_business);
  FOR t IN SELECT id FROM public.customer_order_tracking WHERE id_business = p_id_business AND id_customer = p_id_customer
             AND status IN ('delivered', 'picked_up', 'cancelled')
             AND (delivery_phone IS DISTINCT FROM '[erased]' OR delivery_address IS DISTINCT FROM '[erased]')
             AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL)
             -- FINISHED ORDER (0101): its bill is closed too; an order marked delivered but still unpaid keeps the phone and
             -- address, so the business can still reach whoever owes it
             AND EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = customer_order_tracking.id_reservation
                           AND r.is_discharged) ORDER BY id FOR UPDATE LOOP
    UPDATE public.customer_order_tracking SET delivery_phone = CASE WHEN delivery_phone IS NOT NULL THEN '[erased]' END,
           delivery_address = CASE WHEN delivery_address IS NOT NULL THEN '[erased]' END
     WHERE id_business = p_id_business AND id = t.id;
    PERFORM public.fn_log(p_id_business, 'customer_order_tracking', t.id, 'update', '{"delivery_phone": "[erased]", "delivery_address": "[erased]"}', NULL, NULL);
    v_n := v_n + 1;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('erased', v_n);
END
$$;
ALTER FUNCTION public.erase_customer_delivery_data(bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.erase_customer_delivery_data(bigint, uuid) FROM PUBLIC;

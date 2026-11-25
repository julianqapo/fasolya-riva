-- 0101_erase_only_closed_bill_orders
--
-- RUNS ON: both
-- WHAT:    CUSTOMER ACCOUNT DELETION RULE: a deleted customer's delivery record is erased only when the order is finished
--          (delivered, picked up or cancelled) AND its bill is closed. An order marked delivered whose bill is still open
--          keeps the phone and address until the bill closes; the next run erases it then.
-- WHY:     staff mark a delivery delivered before the cashier closes the bill. Example: Noor's 30,000 delivery is marked
--          delivered, the driver forgot the cash, Noor deletes her account; that night her phone and address became
--          "[erased]" while the bill still waited for 30,000, and the restaurant could no longer reach her.
-- MATCHES: sql/rpc/erase_customer_delivery_data.sql; sql/RULES.md CUSTOMER ACCOUNT DELETION RULE

-- rpc/erase_customer_delivery_data.sql
CREATE OR REPLACE FUNCTION public.erase_customer_delivery_data(p_id_business bigint, p_id_customer uuid)
RETURNS jsonb
LANGUAGE plpgsql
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

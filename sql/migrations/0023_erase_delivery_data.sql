-- 0023_erase_delivery_data
--
-- RUNS ON: both
-- WHAT:    erase_customer_delivery_data, which a business runs on its own source of truth for each deleted
--          customer (CUSTOMER ACCOUNT DELETION RULE step 3), and its grant to the local server program's role.
-- WHY:     Delivery records are the business's own; a customer's request never changes them, so each business
--          erases them itself (hybrid: the local server; cloud mode: the cloud's hourly job).
-- MATCHES: sql/rpc/erase_customer_delivery_data.sql

-- rpc/erase_customer_delivery_data.sql
CREATE FUNCTION public.erase_customer_delivery_data(p_id_business bigint, p_id_customer uuid)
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
             AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL) ORDER BY id FOR UPDATE LOOP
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

GRANT EXECUTE ON FUNCTION public.erase_customer_delivery_data(bigint, uuid) TO fasolya_local_server;

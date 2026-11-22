-- 0009_local_sync_enqueue
--
-- RUNS ON: local
-- WHAT:    Creates fn_sync_enqueue and its trigger a_sync_enqueue on every synced table.
-- WHY:     Only the local server of a hybrid business queues its changes for the cloud.
-- MATCHES: sql/triggers/fn_sync_enqueue.sql

-- triggers/fn_sync_enqueue.sql
CREATE FUNCTION public.fn_sync_enqueue()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_row jsonb := CASE WHEN TG_OP = 'DELETE' THEN pg_catalog.to_jsonb(OLD) ELSE pg_catalog.to_jsonb(NEW) END;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock((v_row ->> 'id_business')::bigint);
  INSERT INTO public.sync_queue (id_business, table_name, record_id, op, payload, next_attempt_at)
  VALUES ((v_row ->> 'id_business')::bigint, TG_TABLE_NAME, (v_row ->> 'id')::bigint,
          CASE WHEN TG_OP = 'DELETE' THEN 'delete'::public.sync_op ELSE 'upsert'::public.sync_op END, v_row, pg_catalog.now());
  PERFORM pg_catalog.pg_notify('sync_queue', v_row ->> 'id_business');
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_sync_enqueue() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_enqueue() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER a_sync_enqueue AFTER INSERT OR UPDATE OR DELETE ON public.%I
      FOR EACH ROW EXECUTE FUNCTION public.fn_sync_enqueue()', t);
  END LOOP;
END $$;

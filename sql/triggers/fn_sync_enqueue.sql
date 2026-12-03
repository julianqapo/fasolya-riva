-- fn_sync_enqueue() RETURNS trigger
--
-- RUNS ON:  local only
-- PURPOSE:  Hybrid mode: every change to a synced table on the local server adds a new sync_queue row
--           with the full row, in the same transaction, so it reaches the cloud in commit order (SYNC
--           RULES, NO COALESCING RULE). Its trigger is named a_sync_enqueue so it runs before every
--           other AFTER trigger of the table (ENQUEUE FIRST RULE). Wakes the sync worker and tells the local
--           server's live updates which table changed (NOTIFY on channel sync_queue, at commit, 0156): the
--           payload is {"id_business", "table", "op"} only, never the row, because any session on the
--           database may LISTEN; Postgres sends one copy per transaction of each distinct payload.
-- KIND:     COMPUTE
-- ATTACHED: a_sync_enqueue AFTER INSERT OR UPDATE OR DELETE FOR EACH ROW on every table of group 1, local server only
-- TABLES:   sync_queue (insert)
-- LOCKS:    the business lock first (ORDER GUARANTEE: queue ids are given in commit order)
-- ERRORS:   none of its own.

CREATE FUNCTION public.fn_sync_enqueue()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_row jsonb := CASE WHEN TG_OP = 'DELETE' THEN pg_catalog.to_jsonb(OLD) ELSE pg_catalog.to_jsonb(NEW) END;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock((v_row ->> 'id_business')::bigint);
  INSERT INTO public.sync_queue (id_business, table_name, record_id, op, payload, next_attempt_at)
  VALUES ((v_row ->> 'id_business')::bigint, TG_TABLE_NAME, (v_row ->> 'id')::bigint,
          CASE WHEN TG_OP = 'DELETE' THEN 'delete'::public.sync_op ELSE 'upsert'::public.sync_op END, v_row, pg_catalog.now());
  PERFORM pg_catalog.pg_notify('sync_queue', pg_catalog.jsonb_build_object('id_business', (v_row ->> 'id_business')::bigint,
    'table', TG_TABLE_NAME, 'op', TG_OP)::text);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_sync_enqueue() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_sync_enqueue() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER a_sync_enqueue AFTER INSERT OR UPDATE OR DELETE ON public.%I
      FOR EACH ROW EXECUTE FUNCTION public.fn_sync_enqueue()', t);
  END LOOP;
END $$;

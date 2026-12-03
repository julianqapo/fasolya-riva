-- fn_mirror_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  SYNC LOCK GUARD: on the cloud, the copy of a hybrid business is read-only; every write goes to its local
--           server. Sync pushes are not blocked: the trigger skips while apply_sync_batch saves them (SYNC PUSH SESSION RULE). Every business starts in cloud
--           mode (CLOUD FIRST RULE), so sign-up and set-up are never blocked.
--           One exception (owner, 2026-11-27, 0125): a customer's "ask for the bill" (ask_for_bill) may change
--           reservation.bill_requested_at alone on the cloud copy of a hybrid business, and only from inside ask_for_bill
--           (it sets app.bill_request for its own transaction); the shop's copy wins on the next sync.
-- KIND:     GUARD
-- ATTACHED: trg_<table>_mirror_guard BEFORE INSERT OR UPDATE OR DELETE FOR EACH ROW on every table of group 1
-- TABLES:   business (read)
-- LOCKS:    none (sync_type changes only under the business lock, which the write already holds)
-- ERRORS:   HYBRID_READ_ONLY.

CREATE FUNCTION public.fn_mirror_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := CASE WHEN TG_OP = 'DELETE' THEN OLD.id_business ELSE NEW.id_business END;
BEGIN
  -- "not local" means cloud: hosted Supabase cannot set app.origin, so it is empty there (0031)
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND NOT (TG_TABLE_NAME = 'reservation' AND TG_OP = 'UPDATE' AND pg_catalog.current_setting('app.bill_request', true) = 'on'
              AND (pg_catalog.to_jsonb(NEW) - 'bill_requested_at') = (pg_catalog.to_jsonb(OLD) - 'bill_requested_at'))
     AND EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND sync_type = 'hybrid') THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY',
      pg_catalog.format('business %s is hybrid: its cloud copy is read-only, write to the local server', v_biz), TG_TABLE_NAME, NULL);
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END
$$;
ALTER FUNCTION public.fn_mirror_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_mirror_guard() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_mirror_guard BEFORE INSERT OR UPDATE OR DELETE ON public.%1$I
      FOR EACH ROW WHEN (pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name) EXECUTE FUNCTION public.fn_mirror_guard()', t);
  END LOOP;
END $$;

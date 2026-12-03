-- fn_block_on_lockdown() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Backstop of the business lock on every synced table: every row written takes the business
--           lock and is refused on a closed, locked or replaced business, even if a function forgot to
--           call fn_block_on_lockdown(id_business) first. It skips during a sync push (SYNC PUSH SESSION RULE).
-- KIND:     GUARD
-- ATTACHED: trg_<table>_block_on_lockdown BEFORE INSERT OR UPDATE OR DELETE FOR EACH ROW on every table
--           of group 1 (BOTH, SYNCED)
-- TABLES:   business, business_sync (read, through fn_block_on_lockdown(bigint))
-- LOCKS:    the business lock (advisory), taken again harmlessly if the function already holds it
-- ERRORS:   those of fn_block_on_lockdown(bigint): NOT_FOUND, BUSINESS_CLOSED, SYNC_LOCKDOWN, SERVER_REPLACED.

CREATE FUNCTION public.fn_block_on_lockdown()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_block_on_lockdown(CASE WHEN TG_OP = 'DELETE' THEN OLD.id_business ELSE NEW.id_business END);
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END
$$;
ALTER FUNCTION public.fn_block_on_lockdown() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_block_on_lockdown() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_block_on_lockdown BEFORE INSERT OR UPDATE OR DELETE ON public.%1$I
      FOR EACH ROW WHEN (pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name) EXECUTE FUNCTION public.fn_block_on_lockdown()', t);
  END LOOP;
END $$;

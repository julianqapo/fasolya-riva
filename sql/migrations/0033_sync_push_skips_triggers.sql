-- 0033_sync_push_skips_triggers
--
-- RUNS ON: both
-- WHAT:    Every trigger on a synced table (group 1) gets one more condition in its WHEN clause: it skips while a sync
--          push is saving rows (app.sync_push = 'on' AND the current role is fasolya_sync_apply, the owner of
--          apply_sync_batch). Not changed: the append-only guards (fn_raise_immutable), trg_reservation_discharge_joins
--          (BILL CLOSED CLEANUP RULE) and the local server's enqueue trigger (fn_sync_enqueue).
-- WHY:     SYNC PUSH SESSION RULE fallback: hosted Supabase does not let fasolya_sync_apply set
--          session_replication_role (tested on the dev project, 2026-11-22), so a push could not turn triggers off and
--          every pushed sale would be counted a second time by the cloud's own totals (or refused by the SYNC LOCK
--          GUARD). The check sits in the WHEN clause, not in the trigger functions: they run as fasolya_api (SECURITY
--          DEFINER), so inside them current_user is never fasolya_sync_apply. A login cannot set app.sync_push and is
--          never fasolya_sync_apply, so it can never skip a trigger. On the local server nothing changes: nothing there
--          runs as fasolya_sync_apply.
-- MATCHES: the CREATE TRIGGER statements of every sql/triggers/ file except fn_raise_immutable.sql,
--          fn_reservation_discharge_joins.sql and fn_sync_enqueue.sql; sql/RULES.md SYNC PUSH SESSION RULE.

DO $$
DECLARE
  r record; v_def text;
  v_skip constant text := '(pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name)';
BEGIN
  FOR r IN
    SELECT t.oid, t.tgname, c.relname
      FROM pg_catalog.pg_trigger t
      JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
      JOIN pg_catalog.pg_proc p ON p.oid = t.tgfoid
     WHERE n.nspname = 'public' AND NOT t.tgisinternal
       AND c.relname = ANY (ARRAY['currency', 'staff', 'access_permission', 'exchange_rate', 'exchange_rate_history', 'business_summary', 'monthly_business_summary_snapshot', 'business_invoice_counter', 'place', 'booking', 'menu', 'menu_printer', 'product', 'product_price', 'product_price_history', 'product_img', 'product_prep', 'supplier', 'business_supplier_summary', 'expenditure_type', 'shortcut_order', 'invoice', 'invoice_discount', 'invoice_transaction', 'product_finish', 'reservation', 'reservation_discount', 'business_customer', 'reservation_order', 'product_finish_movement', 'reservation_transaction', 'expenditure', 'add_take_money', 'customer_order_tracking', 'order_status', 'log'])
       AND p.proname NOT IN ('fn_raise_immutable', 'fn_reservation_discharge_joins', 'fn_sync_enqueue')
     ORDER BY c.relname, t.tgname
  LOOP
    v_def := pg_catalog.pg_get_triggerdef(r.oid);
    IF v_def ~ ' WHEN \(' THEN
      v_def := pg_catalog.regexp_replace(v_def, ' WHEN \((.*)\) EXECUTE FUNCTION ', ' WHEN (' || v_skip || ' AND (\1)) EXECUTE FUNCTION ');
    ELSE
      v_def := pg_catalog.replace(v_def, ' EXECUTE FUNCTION ', ' WHEN ' || v_skip || ' EXECUTE FUNCTION ');
    END IF;
    EXECUTE pg_catalog.format('DROP TRIGGER %I ON public.%I', r.tgname, r.relname);
    EXECUTE v_def;
  END LOOP;
END $$;

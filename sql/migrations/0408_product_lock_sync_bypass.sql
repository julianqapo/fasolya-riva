-- 0408_product_lock_sync_bypass
--
-- RUNS ON: both
-- WHAT:    Restores the sync push bypass condition on trg_product_lock_fields (public.product) so apply_sync_batch
--          (fasolya_sync_apply with app.sync_push = 'on') is not blocked by PRODUCT_LOCKED. No table, function or grant
--          changes.
-- WHY:     Migration 0366_unit_piece_kilo_litre dropped and recreated trg_product_lock_fields without the
--          (current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
--          guard that every other Group 1 guard trigger keeps (SYNC PUSH SESSION RULE). A hybrid shop PC that had not yet
--          run 0366 (or any pushed product update differing in unit or is_prepared on a product with stock/sales) would fail
--          on the cloud with PRODUCT_LOCKED and stall the sync queue (review, 2026-12-23).
-- SAFE:    Drops and recreates one trigger on public.product matching sql/triggers/fn_product_lock_fields.sql. Normal staff
--          and direct updates to unit or is_prepared on a product with stock, a cost or a sale are still refused with
--          PRODUCT_LOCKED.
-- MATCHES: sql/triggers/fn_product_lock_fields.sql

DROP TRIGGER IF EXISTS trg_product_lock_fields ON public.product;
CREATE TRIGGER trg_product_lock_fields BEFORE UPDATE ON public.product
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.unit IS DISTINCT FROM NEW.unit OR OLD.is_prepared IS DISTINCT FROM NEW.is_prepared)
 ) EXECUTE FUNCTION public.fn_product_lock_fields();

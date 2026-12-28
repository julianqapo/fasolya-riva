-- fn_product_finish_expiry_range() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  DATABASE IS THE GATE RULE (0446): a stock batch's expiry_date, when set, must be between 2000-01-01 and
--           2199-12-31 (EXPIRY_INVALID). Checked first by receive_stock, fn_receive_lines and correct_batch.
--           Why a guard trigger instead of a table CHECK on an existing synced column (SAFE CONSTRAINT RULE):
--             1. Existing rows saved before 0446 with a mistyped year (e.g. 0202-12-01) must still allow sales,
--                stock-outs and legacy 4-arg corrections (which update item_left/quantity without touching
--                expiry_date); a table CHECK (even NOT VALID) re-runs on every UPDATE and would break checkout.
--             2. Sync pushes from an older hybrid shop PC (app.sync_push = 'on', fasolya_sync_apply) must never
--                jam sync_queue before that shop PC updates to 0446.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_product_finish_expiry_range_insert BEFORE INSERT ON product_finish FOR EACH ROW (skips sync pushes,
--           when expiry_date is not null);
--           trg_product_finish_expiry_range_update BEFORE UPDATE OF expiry_date ON product_finish FOR EACH ROW
--           (skips sync pushes, when expiry_date changed and new expiry_date is not null)
-- TABLES:   product_finish
-- LOCKS:    none
-- ERRORS:   EXPIRY_INVALID

CREATE FUNCTION public.fn_product_finish_expiry_range()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.expiry_date IS NOT NULL AND NEW.expiry_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('EXPIRY_INVALID', 'an expiry day from 2000 to 2199', 'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_expiry_range() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_expiry_range() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_expiry_range_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.expiry_date IS NOT NULL)
  EXECUTE FUNCTION public.fn_product_finish_expiry_range();
CREATE TRIGGER trg_product_finish_expiry_range_update BEFORE UPDATE OF expiry_date ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.expiry_date IS DISTINCT FROM OLD.expiry_date AND NEW.expiry_date IS NOT NULL)
  EXECUTE FUNCTION public.fn_product_finish_expiry_range();

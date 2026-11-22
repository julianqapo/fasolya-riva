-- fn_product_finish_block_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A batch may be deleted only while nothing has moved from it (a typing mistake). A batch with a
--           movement is history: fix it with correct_batch.
-- KIND:     GUARD
-- ATTACHED: trg_product_finish_block_delete BEFORE DELETE ON product_finish FOR EACH ROW
-- TABLES:   product_finish_movement (read)
-- LOCKS:    none (the delete holds the batch row)
-- ERRORS:   BATCH_HAS_MOVEMENTS.

CREATE FUNCTION public.fn_product_finish_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = OLD.id_business AND id_product_finish = OLD.id) THEN
    PERFORM public.fn_raise('BATCH_HAS_MOVEMENTS',
      pg_catalog.format('cannot delete batch %s.%s: stock already moved from it', OLD.id_business, OLD.id), 'product_finish', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_product_finish_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_block_delete BEFORE DELETE ON public.product_finish
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_finish_block_delete();

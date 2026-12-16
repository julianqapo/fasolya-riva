-- 0363_delete_batch_checks_first
--
-- RUNS ON: both
-- WHAT:    delete_unused_batch checks first: a batch stock already moved from is refused with
--          BATCH_HAS_MOVEMENTS before the delete is tried. A batch nothing was taken from deletes exactly
--          as before: stock and the invoice go back by trigger. The table trigger
--          (trg_product_finish_block_delete) stays as the backstop for a delete written straight into the table.
-- WHY:     the refusal must be the function's own coded answer, checked before anything is removed, never
--          left to the delete itself failing.
-- SAFE:    the same code and message the trigger already raised; a batch with no movement is untouched.
-- MATCHES: sql/rpc/delete_unused_batch.sql
-- TESTS:   sql_test/attack/06_stock.sql (H14)

-- rpc/delete_unused_batch.sql
CREATE OR REPLACE FUNCTION public.delete_unused_batch(p_id_product_finish bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_prod bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  -- a used batch is history: refuse here, with its code, before the delete (0363)
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish) THEN
    PERFORM public.fn_raise('BATCH_HAS_MOVEMENTS',
      pg_catalog.format('cannot delete batch %s.%s: stock already moved from it', l.o_id_business, p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  DELETE FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'delete', pg_catalog.jsonb_build_object(
    'id_product', b.id_product, 'quantity', b.quantity, 'total_cost', b.total_cost, 'cost', b.cost, 'id_invoice', b.id_invoice), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('deleted', true);
END
$$;
ALTER FUNCTION public.delete_unused_batch(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_unused_batch(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_unused_batch(bigint) TO authenticated;

-- delete_unused_batch(p_id_product_finish bigint) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Deletes a batch nothing was taken from (a typing mistake: wrong product or invoice). Stock and the
--            invoice go back by trigger. A batch with any movement is history and is refused.
-- INPUTS:    the batch
-- OUTPUT:    {"deleted": true}
-- TABLES:    product_finish (delete), product_finish_movement (read), log
-- LOCKS:     business lock and staff row; the product FOR UPDATE, then the batch FOR UPDATE
-- CHECKS:    permission 'receive_stock'; batch in this business (NOT_FOUND); no movement (BATCH_HAS_MOVEMENTS, checked before the delete, 0363; the table trigger stays as the backstop)
-- CALLED BY: a supplier's page, on an invoice's line (owner, 2026-12-19); since 0371 every new batch is bought (STOCK FROM AN INVOICE RULE)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, BATCH_HAS_MOVEMENTS, OVERPAY (its invoice is paid more than it
--            would come to: the supplier's refund first, trg_invoice_paid_above_total, 0254), SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259)

CREATE FUNCTION public.delete_unused_batch(p_id_product_finish bigint)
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

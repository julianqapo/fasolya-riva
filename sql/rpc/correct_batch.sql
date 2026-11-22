-- correct_batch(p_id_product_finish bigint, p_quantity numeric, p_cost bigint, p_note text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Fixes a batch saved with the wrong quantity or cost, even after sales, and everything that came
--            from it: what is left, the product's stock, the invoice and the supplier's debt, and the cost of
--            every line sold from it (BATCH CORRECTION RULE). What customers owe or paid never changes.
-- INPUTS:    the batch; the right quantity and cost per unit; a note
-- OUTPUT:    {"id_product_finish": the batch}
-- TABLES:    reservation, product_finish (lock), product_finish_movement, invoice (read), reservation_order (update), log
-- LOCKS:     business lock and staff row; every bill with a line on this batch FOR UPDATE in id order, then the batch
--            FOR UPDATE (LOCK BEFORE READ order bill → batch)
-- CHECKS:    permission 'receive_stock'; batch in this business (NOT_FOUND); quantity > 0, cost >= 0 (NEGATIVE_VALUE);
--            not smaller than what already left it (BATCH_TOO_SMALL); no new bill used it meanwhile (BATCH_BUSY);
--            its invoice not paid above its new total (OVERPAY)
-- CALLED BY: stock page
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Not keyed: running it twice with the same values changes nothing more.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, NEGATIVE_VALUE, BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY

CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_cost bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_moved numeric; v_paid bigint; v_final bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_cost IS NULL OR p_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and cost 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  UPDATE public.product_finish SET quantity = p_quantity, cost = p_cost WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF b.id_invoice IS NOT NULL THEN
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = b.id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', 'the invoice would be paid more than its new total; record the supplier''s refund first',
        'invoice', b.id_invoice);
    END IF;
  END IF;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update', pg_catalog.jsonb_build_object(
    'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
    'cost', pg_catalog.jsonb_build_object('old_value', b.cost, 'new_value', p_cost), 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, bigint, text) TO authenticated;

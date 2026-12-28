-- correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost numeric, p_note text DEFAULT NULL,
--   p_expiry_date date DEFAULT NULL, p_set_expiry boolean DEFAULT false) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Fixes a batch saved with the wrong quantity, total or expiry date, even after sales, and everything that came
--            from it: what is left, the product's stock, the invoice and the supplier's debt, and the cost of
--            every line sold from it (BATCH CORRECTION RULE; expiry_date added in 0446). What customers owe or paid never changes.
-- INPUTS:    the batch; the right quantity and p_total_cost, what the supplier charged for the whole batch (BATCH TOTAL
--            RULE: the cost of one unit is derived); a note; p_expiry_date (date or NULL to clear) applied only when
--            p_set_expiry is true (default false keeps the existing expiry date for older 4-arg callers)
-- OUTPUT:    {"id_product_finish": the batch}
-- TABLES:    reservation, product_finish (lock), product_finish_movement, invoice (read), reservation_order (update), log
-- LOCKS:     business lock and staff row; every bill with a line on this batch FOR UPDATE in id order, then the
--            product FOR UPDATE, then the batch FOR UPDATE (bill → product → batch); its invoice by the batch's trigger
-- CHECKS:    permission 'receive_stock'; batch in this business (NOT_FOUND); quantity > 0, total >= 0 (NEGATIVE_VALUE);
--            when p_set_expiry is true and p_expiry_date is set, 2000-01-01 to 2199-12-31 (EXPIRY_INVALID, 0446);
--            not smaller than what already left it (BATCH_TOO_SMALL); no new bill used it meanwhile (BATCH_BUSY);
--            its invoice's total not lowered below what is paid on it (OVERPAY, by the table: INVOICE PAID ABOVE TOTAL
--            RULE, 0254). A total that goes up is saved even on an invoice paid above it (0341). Why: paid in advance,
--            500,000 on 100 crates of 400,000, the fix to 110 crates (440,000) was refused as "paid too much".
-- CALLED BY: a supplier's page, on an invoice's line (owner, 2026-12-19); since 0371 every new batch is bought (STOCK FROM AN INVOICE RULE)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Not keyed: running it twice with the same values changes nothing more.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, NEGATIVE_VALUE, EXPIRY_INVALID (0446), BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, QUANTITY_DECIMALS,
--            NUMBER_TOO_BIG (the quantity, the total or the cost of one: NUMBER LIMIT RULE, 0144), SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259, 0446), AMOUNT_DECIMALS (fn_check_amount),
--            PRODUCT_REMOVED (stock going back on a removed product, by trigger: REMOVED PRODUCT RULE, 0346)

CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost numeric,
  p_note text DEFAULT NULL, p_expiry_date date DEFAULT NULL, p_set_expiry boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_prod bigint; v_moved numeric; v_expiry date;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF FOUND THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  END IF;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product_finish', p_id_product_finish);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product_finish', p_id_product_finish);
  IF COALESCE(p_set_expiry, false) AND p_expiry_date IS NOT NULL
     AND p_expiry_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('EXPIRY_INVALID', 'an expiry day from 2000 to 2199', 'product_finish', p_id_product_finish);
  END IF;
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  v_expiry := CASE WHEN COALESCE(p_set_expiry, false) THEN p_expiry_date ELSE b.expiry_date END;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  -- its triggers derive cost and cost_base from the total (BATCH TOTAL RULE) and redo item_left and the invoice
  UPDATE public.product_finish SET quantity = p_quantity, total_cost = p_total_cost, expiry_date = v_expiry
   WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update',
    pg_catalog.jsonb_build_object(
      'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
      'total_cost', pg_catalog.jsonb_build_object('old_value', b.total_cost, 'new_value', p_total_cost), 'note', p_note)
    || CASE WHEN COALESCE(p_set_expiry, false) AND b.expiry_date IS DISTINCT FROM v_expiry
            THEN pg_catalog.jsonb_build_object('expiry_date', pg_catalog.jsonb_build_object('old_value', b.expiry_date, 'new_value', v_expiry))
            ELSE '{}'::jsonb END,
    l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) TO authenticated;

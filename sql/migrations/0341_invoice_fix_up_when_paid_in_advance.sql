-- 0341_invoice_fix_up_when_paid_in_advance
--
-- RUNS ON: both
-- WHAT:    correct_batch and set_discount no longer refuse with OVERPAY whenever an invoice is paid above its total. The table
--          rule (trg_invoice_paid_above_total, 0254) is the only check: a change may not lower the total below what is paid.
-- WHY:     audit #20 (owner, 2026-12-15): paid in advance, an invoice can be paid above its goods (PAYING A SUPPLIER IN
--          ADVANCE), and then every fix was refused, even one that raises the total. Example: 500,000 paid to Abu Ali, 100
--          crates of 400,000 arrive; fixing them to 110 crates (440,000) was refused as "paid too much".
-- SAFE:    same inputs and answers; only fewer refusals. A total lowered below what is paid is still refused, by the table.
-- MATCHES: sql/rpc/correct_batch.sql, sql/rpc/set_discount.sql
-- TESTS:   sql_test/attack/74_invoice_paid_above_total.sql (IV10)

-- rpc/correct_batch.sql
CREATE OR REPLACE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost numeric, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_prod bigint; v_moved numeric;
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
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  -- its triggers derive cost and cost_base from the total (BATCH TOTAL RULE) and redo item_left and the invoice
  UPDATE public.product_finish SET quantity = p_quantity, total_cost = p_total_cost WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update', pg_catalog.jsonb_build_object(
    'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
    'total_cost', pg_catalog.jsonb_build_object('old_value', b.total_cost, 'new_value', p_total_cost), 'note', p_note), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, numeric, text) TO authenticated;

-- rpc/set_discount.sql
CREATE OR REPLACE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_closed boolean;
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) OR p_type IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice, and a type', NULL, NULL);
  END IF;
  -- ONE WRITE-OFF PERMISSION RULE (0262): a bill's discount is in 'corrections' too; a 100% discount closed an eaten bill free
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'corrections' ELSE 'receive_stock' END);
  IF p_value IS NULL OR p_value <= 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'a discount must be more than 0', NULL, NULL);
  END IF;
  PERFORM public.fn_check_amount(p_value, NULL, NULL);   -- NUMBER LIMIT RULE (0144); a percent is also at most 100, below
  IF p_type = 'percent' AND p_value > 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a percent discount is 1 to 100', NULL, NULL);
  END IF;
  IF p_id_reservation IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN   -- CLOSED BILL RULE (0089): a bill at 0 would keep its total and slip past the balance check
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
    END IF;
    INSERT INTO public.reservation_discount (id_business, id_reservation, id_staff, type, value)
    VALUES (l.o_id_business, p_id_reservation, l.o_id_staff, p_type, p_value)
    ON CONFLICT (id_business, id_reservation) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value, id_staff = EXCLUDED.id_staff
    RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    INSERT INTO public.invoice_discount (id_business, id_invoice, type, value)
    VALUES (l.o_id_business, p_id_invoice, p_type, p_value)
    ON CONFLICT (id_business, id_invoice) DO UPDATE SET type = EXCLUDED.type, value = EXCLUDED.value
    RETURNING id INTO v_id;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) TO authenticated;

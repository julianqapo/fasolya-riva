-- 0371_stock_only_from_an_invoice
--
-- RUNS ON: both
-- WHAT:    No new batch is "made here" ('production'): every new product_finish row is bought on a supplier's invoice.
--          receive_stock refuses 'production' with BATCH_NEEDS_INVOICE, and the batch guard trigger refuses the same row
--          written straight into the table (STOCK FROM AN INVOICE RULE, owner 2026-12-19).
-- WHY:     Everything the shop makes is a prepared product (MENU MAKES PREPARED RULE), and a prepared product has no
--          stock (PRODUCT_IS_PREPARED). So a batch made here could only add stock to a bought product. Example:
--          Inventory's Made batch put 10 kg "made here" on Basmati rice, which the shop only buys.
-- SAFE:    Batches already saved as 'production' stay and keep working (sold, marked out, recounted): the guard runs on
--          INSERT only, and skips sync pushes and the first copy, as it did before. No column or input changes.
-- MATCHES: sql/rpc/receive_stock.sql; sql/triggers/fn_product_finish_not_prepared.sql; sql/tables/product_finish.sql;
--          sql/RULES.md (STOCK FROM AN INVOICE RULE)
-- TESTS:   sql_test/attack/06_stock.sql (H04), sql_test/attack/22_database_gate.sql (T08)

-- triggers/fn_product_finish_not_prepared.sql
CREATE OR REPLACE FUNCTION public.fn_product_finish_not_prepared()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.product p WHERE p.id_business = NEW.id_business AND p.id = NEW.id_product AND p.is_prepared) THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', pg_catalog.format('product %s is cooked to order and has no stock', NEW.id_product), 'product', NEW.id_product);
  END IF;
  -- STOCK FROM AN INVOICE RULE (0371): batches already saved as 'production' stay; no new one is made
  IF NEW.source IS DISTINCT FROM 'purchase' THEN
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', pg_catalog.format('stock for product %s comes in only on a supplier''s invoice', NEW.id_product), 'product', NEW.id_product);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_not_prepared() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_not_prepared() FROM PUBLIC;

-- rpc/receive_stock.sql
CREATE OR REPLACE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric, p_source public.batch_source,
  p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; p public.product%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock', pg_catalog.jsonb_build_object(
    'p', p_id_product, 'q', p_quantity, 'c', p_total_cost, 's', p_source, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product', p_id_product);
  IF p_source = 'production' THEN   -- STOCK FROM AN INVOICE RULE (0371); trg_product_finish_not_prepared is the backstop
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', 'stock comes in only on a supplier''s invoice', 'product', p_id_product);
  END IF;
  IF p_source IS NULL OR (p_source = 'purchase') <> (p_id_invoice IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a purchase needs its invoice; in-house production has none', 'product', p_id_product);
  END IF;
  IF p_id_invoice IS NOT NULL THEN
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
  END IF;
  -- cost and cost_base are derived from the total by trg_product_finish_set_cost_base (BATCH TOTAL RULE)
  INSERT INTO public.product_finish (id_business, id_product, source, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_source, p_id_invoice, p_quantity, 0, p_total_cost, 0, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'total_cost', p_total_cost, 'source', p_source, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, public.batch_source, bigint, date) TO authenticated;

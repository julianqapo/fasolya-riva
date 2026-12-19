-- receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric, p_source public.batch_source,
--   p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds one stock batch bought on a supplier invoice ('purchase', total in the invoice's currency). 'production'
--            (made in-house) is refused since 0371 (STOCK FROM AN INVOICE RULE, owner 2026-12-19): what the shop makes is a
--            prepared product with no stock. The batch is saved at the total typed from the supplier's paper; its cost of
--            one unit is derived (BATCH TOTAL RULE). Stock and the invoice's totals follow by trigger.
-- INPUTS:    p_request_key; the product; how many (in its unit); p_total_cost, what the supplier charged for the whole batch,
--            as on the paper (only the user knows it, MINIMUM INPUT RULE); purchase or production; the invoice (purchase
--            only); the expiry date
-- OUTPUT:    {"id_product_finish": the batch}
-- TABLES:    product, invoice (read), product_finish (insert), log
-- LOCKS:     business lock and staff row, request_key; the product FOR UPDATE, then the invoice FOR UPDATE (by trigger)
-- CHECKS:    permission 'receive_stock'; product in this business, not removed (NOT_FOUND), not made in the kitchen
--            (PRODUCT_IS_PREPARED); quantity > 0 and total >= 0 (NEGATIVE_VALUE); an invoice of this business for a
--            purchase and none for production (INVALID_VALUE, NOT_FOUND); never 'production' (BATCH_NEEDS_INVOICE, 0371)
-- CALLED BY: no screen since 0371: Inventory's Made batch is gone, and a supplier's paper uses receive_stock_lines and
--            create_invoice_with_stock (fn_receive_lines)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, PRODUCT_IS_PREPARED, BATCH_NEEDS_INVOICE, NEGATIVE_VALUE, INVALID_VALUE,
--            QUANTITY_DECIMALS, NUMBER_TOO_BIG (the quantity, the total or the cost of one: NUMBER LIMIT RULE, 0144), SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259), AMOUNT_DECIMALS (fn_check_amount)

CREATE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric, p_source public.batch_source,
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

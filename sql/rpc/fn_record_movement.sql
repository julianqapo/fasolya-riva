-- fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
--   p_quantity numeric, p_note text) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The shared body of record_damage, record_write_off, record_consumption and record_return_to_supplier:
--            one movement out of the batch staff chose (never FEFO: only they know which batch it was).
-- INPUTS:    which function and movement type, the request key, the batch, how many, a note
-- OUTPUT:    {"id": the movement}
-- TABLES:    product_finish (lock), product_finish_movement (insert), log
-- LOCKS:     business lock and staff row, request_key; the product FOR UPDATE, then the batch FOR UPDATE
-- CHECKS:    permission 'stock_loss'; batch in this business (NOT_FOUND); quantity > 0 (NEGATIVE_VALUE); a return only
--            from a purchased batch (INVALID_VALUE); no more than the batch holds (INSUFFICIENT_STOCK, by trigger)
-- CALLED BY: the four record_* functions
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, REQUEST_KEY_*, NOT_FOUND, NEGATIVE_VALUE, INVALID_VALUE, INSUFFICIENT_STOCK,
--            QUANTITY_DECIMALS, NUMBER_TOO_BIG (NUMBER LIMIT RULE, 0144)

CREATE FUNCTION public.fn_record_movement(p_function text, p_type public.movement_type, p_request_key uuid, p_id_product_finish bigint,
  p_quantity numeric, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_prod bigint; b public.product_finish%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, p_function,
    pg_catalog.jsonb_build_object('b', p_id_product_finish, 'q', p_quantity));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN orders above every number, so "<= 0" alone lets it through)
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0', 'product_finish', p_id_product_finish);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product_finish', p_id_product_finish);   -- NUMBER LIMIT RULE (0144)
  IF p_type = 'returned_to_supplier' AND b.source <> 'purchase' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'only a purchased batch can go back to its supplier', 'product_finish', p_id_product_finish);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, note)
  VALUES (l.o_id_business, p_id_product_finish, p_type, p_quantity, l.o_id_staff, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', v_id, 'insert', pg_catalog.jsonb_build_object(
    'type', p_type, 'id_product_finish', p_id_product_finish, 'quantity', p_quantity), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_record_movement(text, public.movement_type, uuid, bigint, numeric, text) FROM PUBLIC;

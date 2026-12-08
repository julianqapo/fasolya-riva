-- 0248_cancel_request_keys
--
-- RUNS ON: both
-- WHAT:    cancel_movement, cancel_invoice_transaction, cancel_expenditure and cancel_add_take_money take a request key
--          (p_request_key, last, DEFAULT NULL; REQUEST KEY RULE), as cancel_transaction does since 0231: "Try again" after a
--          lost reply returns the first result instead of ALREADY_CANCELLED. Without a key each works as before.
-- WHY:     On slow Wi-Fi the cancel was saved but its reply was lost, and Try again showed "Already cancelled", so staff
--          could not tell whether it worked. Nothing was saved twice. Example: the manager cancels a mistyped 50,000
--          expense, the Wi-Fi drops, Try again says "Already cancelled", and they call the owner to ask whether it is gone.
-- SAFE:    The old two inputs keep their names and places and the new one has a default, so an app on the version before
--          still cancels (Going back). No table changes; no row is touched.
-- MATCHES: sql/rpc/cancel_movement.sql, sql/rpc/cancel_invoice_transaction.sql, sql/rpc/cancel_expenditure.sql,
--          sql/rpc/cancel_add_take_money.sql; sql/RULES.md REQUEST KEY RULE
DROP FUNCTION public.cancel_movement(bigint, text);
DROP FUNCTION public.cancel_invoice_transaction(bigint, text);
DROP FUNCTION public.cancel_expenditure(bigint, text);
DROP FUNCTION public.cancel_add_take_money(bigint, text);

-- rpc/cancel_movement.sql
CREATE FUNCTION public.cancel_movement(p_id_product_finish_movement bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.product_finish_movement%ROWTYPE; v_id bigint; v_prod bigint; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('stock_loss');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_movement', pg_catalog.jsonb_build_object('t', p_id_product_finish_movement));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
  SELECT * INTO o FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id = p_id_product_finish_movement;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('movement %s not found', p_id_product_finish_movement),
      'product_finish_movement', p_id_product_finish_movement);
  END IF;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', o.id_product_finish), 'product_finish', o.id_product_finish);
  END IF;
  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  PERFORM 1 FROM public.product_finish WHERE id_business = l.o_id_business AND id = o.id_product_finish FOR UPDATE;
  IF o.id_reversed_movement IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this movement is itself a reversal', 'product_finish_movement', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.product_finish_movement WHERE id_business = l.o_id_business AND id_reversed_movement = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this movement is already reversed', 'product_finish_movement', o.id);
  END IF;
  INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_staff, id_reversed_movement, note)
  VALUES (l.o_id_business, o.id_product_finish, o.type, -o.quantity, l.o_id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish_movement', o.id, 'insert',
    pg_catalog.jsonb_build_object('reversed_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('cancelled', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_movement(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_movement(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_movement(bigint, text, uuid) TO authenticated;

-- rpc/cancel_invoice_transaction.sql
CREATE FUNCTION public.cancel_invoice_transaction(p_id_invoice_transaction bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; o public.invoice_transaction%ROWTYPE; v_id bigint; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_supplier_payment');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_invoice_transaction', pg_catalog.jsonb_build_object('t', p_id_invoice_transaction));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
  SELECT * INTO o FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id = p_id_invoice_transaction;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('row %s not found', p_id_invoice_transaction), 'invoice_transaction', p_id_invoice_transaction);
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = o.id_invoice FOR UPDATE;
  IF o.id_reversed_transaction IS NOT NULL THEN
    PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'invoice_transaction', o.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id_reversed_transaction = o.id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'invoice_transaction', o.id);
  END IF;
  INSERT INTO public.invoice_transaction (id_business, id_supplier, id_invoice, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency, amount_in_invoice_currency, id_staff, id_reversed_transaction, note)
  VALUES (l.o_id_business, o.id_supplier, o.id_invoice, o.id_currency, 1, o.type, o.payment_method, -o.amount, 0, 0, o.id_staff, o.id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'invoice_transaction', o.id, 'insert',
    pg_catalog.jsonb_build_object('cancelled_by', v_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('cancelled', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('cancelled', v_id);
END
$$;
ALTER FUNCTION public.cancel_invoice_transaction(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_invoice_transaction(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_invoice_transaction(bigint, text, uuid) TO authenticated;

-- rpc/cancel_expenditure.sql
CREATE FUNCTION public.cancel_expenditure(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_expense');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_expenditure', pg_catalog.jsonb_build_object('t', p_id));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.expenditure o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'expenditure', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'expenditure', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'expenditure', p_id);
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, recipient_name, id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_expenditure_type')::bigint, (v_old ->> 'id_currency')::bigint, 1, -(v_old ->> 'amount')::numeric, 0,
    (v_old ->> 'payment_method')::public.payment_method, (v_old ->> 'id_staff')::bigint, 'x', p_id, p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_expenditure(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_expenditure(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_expenditure(bigint, text, uuid) TO authenticated;

-- rpc/cancel_add_take_money.sql
CREATE FUNCTION public.cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb; v_prev jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_cash_drawer');
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0248)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'cancel_add_take_money', pg_catalog.jsonb_build_object('t', p_id));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;

  SELECT pg_catalog.to_jsonb(o) INTO v_old FROM public.add_take_money o WHERE o.id_business = l.o_id_business AND o.id = p_id;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'row not found', 'add_take_money', p_id); END IF;
  IF v_old ->> 'id_reversed_transaction' IS NOT NULL THEN PERFORM public.fn_raise('ALREADY_A_REVERSAL', 'this row is itself a cancellation', 'add_take_money', p_id); END IF;
  IF EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_reversed_transaction = p_id) THEN
    PERFORM public.fn_raise('ALREADY_CANCELLED', 'this row is already cancelled', 'add_take_money', p_id);
  END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency,
    id_reversed_transaction, note)
  VALUES (l.o_id_business, (v_old ->> 'id_currency')::bigint, 1, (v_old ->> 'id_staff')::bigint, -(v_old ->> 'amount')::numeric, 0, p_id, p_note)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('cancelled', p_id, 'note', p_note), l.o_id_staff, NULL);
  IF p_request_key IS NOT NULL THEN
    RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_add_take_money(bigint, text, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_add_take_money(bigint, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_add_take_money(bigint, text, uuid) TO authenticated;

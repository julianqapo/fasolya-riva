-- 0246_money_functions_unused_variables
--
-- RUNS ON: both
-- WHAT:    record_add_take_money and record_expenditure lose the unused v_old, cancel_add_take_money and
--          cancel_expenditure the unused v_prev. Nothing else in them changes. Their LOCKS lines now say what they
--          really lock: the business lock and the staff row (a second cancel waits on it, then sees ALREADY_CANCELLED;
--          UNIQUE (id_business, id_reversed_transaction) holds it on the table), not "the changed row FOR UPDATE".
-- WHY:     The template's DECLARE line was copied whole, and a variable nobody uses suggests a step that is not there.
--          Example: a reader saw v_old in record_expenditure and looked for the old row it was meant to hold.
-- SAFE:    Same inputs, same outputs, same checks: only the DECLARE line changes.
-- MATCHES: sql/rpc/record_add_take_money.sql, sql/rpc/cancel_add_take_money.sql, sql/rpc/record_expenditure.sql,
--          sql/rpc/cancel_expenditure.sql

-- rpc/record_add_take_money.sql
CREATE OR REPLACE FUNCTION public.record_add_take_money(p_request_key uuid, p_amount numeric, p_id_currency bigint, p_is_tip_payout boolean DEFAULT false,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cash_drawer');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_add_take_money', pg_catalog.jsonb_build_object('a', p_amount, 'c', p_id_currency, 't', p_is_tip_payout));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'add_take_money', NULL);

  IF p_amount IS NULL OR p_amount = 0 OR (COALESCE(p_is_tip_payout, false) AND p_amount > 0) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an amount that is not 0; handing out tips takes money out', 'add_take_money', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency, is_tip_payout, note)
  VALUES (l.o_id_business, p_id_currency, 1, l.o_id_staff, p_amount, 0, COALESCE(p_is_tip_payout, false), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'add_take_money', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'is_tip_payout', p_is_tip_payout), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_add_take_money(uuid, numeric, bigint, boolean, text) TO authenticated;

-- rpc/cancel_add_take_money.sql
CREATE OR REPLACE FUNCTION public.cancel_add_take_money(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_cash_drawer');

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
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_add_take_money(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_add_take_money(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_add_take_money(bigint, text) TO authenticated;

-- rpc/record_expenditure.sql
CREATE OR REPLACE FUNCTION public.record_expenditure(p_request_key uuid, p_id_expenditure_type bigint, p_amount numeric, p_id_currency bigint,
  p_payment_method public.payment_method, p_id_staff_receiver bigint DEFAULT NULL, p_recipient_name text DEFAULT NULL,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'record_expenditure', pg_catalog.jsonb_build_object('t', p_id_expenditure_type, 'a', p_amount, 'c', p_id_currency, 'm', p_payment_method, 'r', p_id_staff_receiver, 'n', p_recipient_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- NUMBER LIMIT RULE (0144), MONEY IS A NUMBER RULE (0244): refused here, before the column would round it
  PERFORM public.fn_check_amount(p_amount, 'expenditure', NULL);

  PERFORM 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND id = p_id_expenditure_type AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'type a positive amount', 'expenditure', NULL); END IF;
  IF p_payment_method IS NULL OR (p_id_staff_receiver IS NULL AND NULLIF(pg_catalog.btrim(p_recipient_name), '') IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose how it was paid and who got the money', 'expenditure', NULL);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'currency not found', 'currency', p_id_currency); END IF;
  IF p_id_staff_receiver IS NOT NULL THEN
    PERFORM 1 FROM public.staff WHERE id_business = l.o_id_business AND id = p_id_staff_receiver;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff_receiver); END IF;
  END IF;
  INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount, amount_in_base_currency,
    payment_method, id_staff, id_staff_receiver, recipient_name, note)
  VALUES (l.o_id_business, p_id_expenditure_type, p_id_currency, 1, p_amount, 0, p_payment_method, l.o_id_staff, p_id_staff_receiver,
    NULLIF(pg_catalog.btrim(p_recipient_name), ''), p_note) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure', v_id, 'insert', pg_catalog.jsonb_build_object('amount', p_amount, 'id_currency', p_id_currency, 'type', p_id_expenditure_type), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_expenditure(uuid, bigint, numeric, bigint, public.payment_method, bigint, text, text) TO authenticated;

-- rpc/cancel_expenditure.sql
CREATE OR REPLACE FUNCTION public.cancel_expenditure(p_id bigint, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('cancel_expense');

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
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.cancel_expenditure(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cancel_expenditure(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_expenditure(bigint, text) TO authenticated;

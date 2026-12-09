-- 0262_discount_in_one_permission
--
-- RUNS ON: both
-- WHAT:    A bill's discount (set_discount, remove_discount) needs 'corrections', now named "Discounts, write-offs,
--          corrections and refunds", instead of 'give_discount', which no function checks any more; its access_list row
--          stays (access_permission rows point to it). An invoice's discount still needs 'receive_stock'.
-- WHY:     Owner, 2026-12-09: a discount forgives money like a write-off. With its own permission, a login refused the
--          write-off closed an eaten bill free with a 100% discount, and after a cash payment the 100% discount made closing
--          hand the cash back out of the drawer. Example: a table pays Omar 15,000 cash; he sets 100% off and closes; the
--          drawer gives 15,000 back, the night count matches, and Omar keeps the cash.
-- SAFE:    Only the two functions and a permission's name change; same inputs and outputs. A staff member who held only
--          'give_discount' can no longer give a discount until the owner gives them this one (no real business yet).
-- MATCHES: sql/rpc/set_discount.sql, sql/rpc/remove_discount.sql, sql/tables/access_list.sql;
--          sql/RULES.md ONE WRITE-OFF PERMISSION RULE

-- tables/access_list.sql (seed row 7's name)
UPDATE public.access_list SET name = '{"en":"Discounts, write-offs, corrections and refunds","ar":"الخصومات والشطب والتصحيحات والاسترجاع","syr":"ܒܨܪܘ̈ܢܐ، ܫܒܩܬ̈ܐ، ܬܘܪ̈ܨܐ ܘܦܢܝ̈ܬܐ","ku":"داشکاندن، لابردن، ڕاستکردنەوە و گەڕاندنەوەی پارە"}'
 WHERE id = 7 AND code = 'corrections';

-- rpc/set_discount.sql
CREATE OR REPLACE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_id bigint; v_paid numeric; v_final numeric; v_closed boolean;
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
    SELECT amount_paid, final_total INTO v_paid, v_final FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
    IF v_paid > v_final THEN
      PERFORM public.fn_raise('OVERPAY', pg_catalog.format('invoice %s would be paid %s on a total of %s; record the supplier''s refund first',
        p_id_invoice, v_paid, v_final), 'invoice', p_id_invoice);
    END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'update',
      pg_catalog.jsonb_build_object('type', p_type, 'value', p_value, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_discount(bigint, bigint, public.discount_type, numeric) TO authenticated;

-- rpc/remove_discount.sql
CREATE OR REPLACE FUNCTION public.remove_discount(p_id_reservation bigint, p_id_invoice bigint, p_request_key uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_closed boolean; v_id bigint; v_prev jsonb; v_out jsonb := pg_catalog.jsonb_build_object('removed', true);
BEGIN
  IF (p_id_reservation IS NULL) = (p_id_invoice IS NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'give exactly one bill or invoice', NULL, NULL);
  END IF;
  -- ONE WRITE-OFF PERMISSION RULE (0262): a bill's discount is in 'corrections' too; a 100% discount closed an eaten bill free
  SELECT * INTO l FROM public.fn_staff_login(CASE WHEN p_id_reservation IS NOT NULL THEN 'corrections' ELSE 'receive_stock' END);
  IF p_request_key IS NOT NULL THEN   -- a retry of the same tap returns the first result (REQUEST KEY RULE, 0251)
    v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'remove_discount',
      pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_id_invoice));
    IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  END IF;
  IF p_id_reservation IS NOT NULL THEN
    SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
    END IF;
    IF v_closed THEN
      PERFORM public.fn_raise('BILL_CLOSED', 'a closed bill''s discount changes only through refund_bill', 'reservation', p_id_reservation);
    END IF;
    DELETE FROM public.reservation_discount WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this bill has no discount', 'reservation', p_id_reservation); END IF;
    PERFORM public.fn_log(l.o_id_business, 'reservation_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_reservation', p_id_reservation), l.o_id_staff, NULL);
  ELSE
    PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice FOR UPDATE;
    IF NOT FOUND THEN
      PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
    END IF;
    DELETE FROM public.invoice_discount WHERE id_business = l.o_id_business AND id_invoice = p_id_invoice RETURNING id INTO v_id;
    IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this invoice has no discount', 'invoice', p_id_invoice); END IF;
    PERFORM public.fn_log(l.o_id_business, 'invoice_discount', v_id, 'delete', pg_catalog.jsonb_build_object('id_invoice', p_id_invoice), l.o_id_staff, NULL);
  END IF;
  IF p_request_key IS NOT NULL THEN RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, v_out); END IF;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.remove_discount(bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_discount(bigint, bigint, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_discount(bigint, bigint, uuid) TO authenticated;

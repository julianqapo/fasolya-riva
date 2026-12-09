-- set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value numeric) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Sets the one discount of a bill (permission 'corrections', 0262) or of a supplier invoice
--            (permission 'receive_stock'): adds it or changes it. The totals follow by trigger. On a closed
--            bill it fails at the end (BILL_CLOSED): money back after closing is refund_bill. On an invoice
--            it is refused when the invoice would then be paid more than its new total (OVERPAY).
-- INPUTS:    exactly one of the bill and the invoice; 'amount' (how much off, as typed) or 'percent' (above 0, at most 100; 12.5 is 12.5%)
-- OUTPUT:    {"id": the discount row}
-- TABLES:    reservation or invoice (lock), reservation_discount or invoice_discount (upsert), log
-- LOCKS:     business lock and staff row; the bill or the invoice FOR UPDATE; the one-discount UNIQUE rule
-- CHECKS:    one target (INVALID_VALUE); it is in this business (NOT_FOUND); value > 0 (NEGATIVE_VALUE), a
--            percent at most 100 (INVALID_VALUE); a bill still open (BILL_CLOSED, CLOSED BILL RULE); an invoice not
--            overpaid after it (OVERPAY)
-- CALLED BY: bill and invoice screens
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, INVALID_VALUE, NOT_FOUND, NEGATIVE_VALUE, OVERPAY, BILL_CLOSED, NUMBER_TOO_BIG, SUPPLIER_REMOVED (an invoice of a removed supplier, by the table: 0259), AMOUNT_DECIMALS (fn_check_amount)

CREATE FUNCTION public.set_discount(p_id_reservation bigint, p_id_invoice bigint, p_type public.discount_type, p_value numeric)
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

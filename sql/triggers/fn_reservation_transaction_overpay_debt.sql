-- fn_reservation_transaction_overpay_debt() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A debt payment or a forgiven debt can never be more than is still owed on its bill (BILL DEBT
--           RULE), and a debt that goes down (cancelled, moved to another customer, given back) never leaves less owed
--           on its bill than that customer already paid on it (0140): the payment would stay on a bill he no longer
--           owes, and his own other bill would show money owed that he already paid. Reads a cancellation row's values
--           from its original (EFFECTIVE VALUES). A new debt payment with change given back in another currency (0258)
--           may be worth the debt plus that change (app.payment_change_base, set by record_debt_payment for that row).
-- KIND:     GUARD
-- ATTACHED: trg_reservation_transaction_overpay_debt BEFORE INSERT ON reservation_transaction FOR EACH ROW
--           (its name sorts after _fill_base)
-- TABLES:   reservation, business_customer (lock), reservation_transaction (read)
-- LOCKS:    the bill, then the customer, FOR UPDATE
-- ERRORS:   DEBT_OVERPAY, DEBT_ALREADY_PAID.

CREATE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt numeric; v_owed numeric;
BEGIN
  IF NEW.id_reversed_transaction IS NOT NULL THEN
    SELECT * INTO o FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id = NEW.id_reversed_transaction;
    v_type := o.type; v_res := o.id_reservation; v_cust := o.id_business_customer; v_amt := -o.amount_in_base_currency;
  ELSE
    v_type := NEW.type; v_res := NEW.id_reservation; v_cust := NEW.id_business_customer; v_amt := NEW.amount_in_base_currency;
  END IF;
  -- PAID DEBT STAYS (0140): a debt that goes down must still cover what this customer paid or was forgiven on this bill.
  -- Example: Omar's dinner was put on Ahmed's tab by mistake and Ahmed paid 1,000 of it; moving it to Omar first would
  -- leave Ahmed's 1,000 on a bill he no longer owes. Staff cancel that payment first, then move the debt.
  IF v_type = 'debt' AND v_amt < 0 THEN
    PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
    PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
    v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
    IF v_owed + v_amt < 0 THEN
      PERFORM public.fn_raise('DEBT_ALREADY_PAID',
        pg_catalog.format('bill %s: customer %s already paid part of this debt (still owed on it: %s); cancel that payment first',
          v_res, v_cust, v_owed), 'business_customer', v_cust);
    END IF;
    RETURN NEW;
  END IF;
  IF v_type NOT IN ('debt_payment', 'debt_write_off') OR v_amt <= 0 THEN
    RETURN NEW;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = v_res FOR UPDATE;
  PERFORM 1 FROM public.business_customer WHERE id_business = NEW.id_business AND id = v_cust FOR UPDATE;
  v_owed := public.fn_bill_open_debt(NEW.id_business, v_res, v_cust);
  -- a new debt payment with change given back in another currency (0258): only what stays pays the debt, so the money
  -- handed over may be worth the debt plus the change that follows it (app.payment_change_base, set by record_debt_payment
  -- for this one row). Example: $20 (26,200) for a 15,000 debt with 11,200 IQD back.
  -- 0436: only when open debt is > 0, so a bill with 0 debt always refuses DEBT_OVERPAY even if change was supplied.
  IF NEW.id_reversed_transaction IS NULL AND v_type = 'debt_payment' AND v_owed > 0 THEN
    v_owed := v_owed + COALESCE(NULLIF(pg_catalog.current_setting('app.payment_change_base', true), '')::numeric, 0);
  END IF;
  IF v_amt > v_owed THEN
    PERFORM public.fn_raise('DEBT_OVERPAY', pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', v_res, v_owed, v_amt),
      'business_customer', v_cust);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_overpay_debt() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_overpay_debt() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_overpay_debt BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_transaction_overpay_debt();

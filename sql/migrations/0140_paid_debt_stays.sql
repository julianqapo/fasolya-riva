-- 0140_paid_debt_stays
--
-- RUNS ON: both
-- WHAT:    trg_reservation_transaction_overpay_debt also refuses a debt that goes down (cancelled, moved to another customer
--          by correct_transaction, or given back) when it would leave less owed on its bill than that customer already paid
--          or was forgiven on it: DEBT_ALREADY_PAID, "cancel that payment first".
-- WHY:     Found by the database audit (2026-11-27). Example: Omar's dinner (bill 102) was put on Ahmed's tab by mistake;
--          Ahmed paid 1,000 of it; the cashier moved bill 102's debt to Omar. The move was saved, Ahmed's 1,000 stayed on
--          bill 102, and his own bill 101 kept showing 1,500 owed: paying it in full was refused, and paying his real 500
--          left bill 101 showing 1,000 unpaid forever. The customer's total check only caught it when he owed nothing else.
--          Staff now cancel the payment first, move the debt, then record the payment again on the right bill.
-- SAFE:    Replaces one trigger function; no table changes. The trigger skips sync pushes (its WHEN clause), so a shop on
--          the old version never has a pushed row refused (SAFE CONSTRAINT RULE). Rows already saved are not touched.
-- MATCHES: sql/triggers/fn_reservation_transaction_overpay_debt.sql

-- sql/triggers/fn_reservation_transaction_overpay_debt.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_overpay_debt()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE o public.reservation_transaction%ROWTYPE; v_type public.reservation_transaction_type; v_res bigint; v_cust bigint;
        v_amt bigint; v_owed bigint;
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
  IF v_amt > v_owed THEN
    PERFORM public.fn_raise('DEBT_OVERPAY', pg_catalog.format('debt overpay: bill %s owes %s, attempted %s', v_res, v_owed, v_amt),
      'business_customer', v_cust);
  END IF;
  RETURN NEW;
END
$$;

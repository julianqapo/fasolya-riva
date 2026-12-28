-- fn_business_summary_recompute() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Adds one row's own change to the business's running totals (business_summary): drawer cash
--           (cash rows only), tips, supplier debt, and customer debt on the base row. A delta, never a
--           new sum of the whole history, so it costs the same in year 5 as on day 1.
-- KIND:     COMPUTE
-- ATTACHED: A: trg_business_supplier_summary_summary AFTER UPDATE ON business_supplier_summary WHEN total_due
--           changes; B: trg_reservation_transaction_summary; C: trg_invoice_transaction_summary;
--           D: trg_add_take_money_summary; E: trg_expenditure_summary (AFTER INSERT each)
-- TABLES:   business_summary (update), currency (read)
-- LOCKS:    the row's currency summary row, then the base row (one-statement UPDATEs)
-- ERRORS:   none of its own (the drawer and tips guards on business_summary may raise).

CREATE FUNCTION public.fn_business_summary_recompute()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d_balance numeric := 0; d_tips numeric := 0; d_debt numeric := 0; d_cdebt numeric := 0;
BEGIN
  IF TG_TABLE_NAME = 'business_supplier_summary' THEN
    d_debt := NEW.total_due - OLD.total_due;
  ELSIF TG_TABLE_NAME = 'reservation_transaction' THEN
    IF NEW.type IN ('payment', 'refund', 'debt_payment', 'tip', 'overpayment') AND NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
    IF NEW.type = 'tip' THEN d_tips := NEW.amount; END IF;
    IF NEW.type = 'debt' THEN d_cdebt := NEW.amount_in_base_currency;
    ELSIF NEW.type IN ('debt_payment', 'debt_write_off') THEN d_cdebt := -NEW.amount_in_base_currency; END IF;
  ELSIF TG_TABLE_NAME = 'invoice_transaction' THEN
    IF NEW.type IN ('payment', 'refund') AND NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'add_take_money' THEN
    IF NEW.payment_method = 'cash' THEN d_balance := NEW.amount; END IF;
    IF NEW.is_tip_payout THEN d_tips := NEW.amount; END IF;
  ELSIF TG_TABLE_NAME = 'expenditure' THEN
    IF NEW.payment_method = 'cash' THEN d_balance := -NEW.amount; END IF;
  END IF;
  IF d_balance <> 0 OR d_tips <> 0 OR d_debt <> 0 THEN
    UPDATE public.business_summary SET balance = balance + d_balance, tips = tips + d_tips, debt = debt + d_debt
     WHERE id_business = NEW.id_business AND id_currency = NEW.id_currency;
  END IF;
  IF d_cdebt <> 0 THEN
    UPDATE public.business_summary bs SET customer_debt = bs.customer_debt + d_cdebt
      FROM public.currency c
     WHERE bs.id_business = NEW.id_business AND c.id_business = bs.id_business AND c.id = bs.id_currency AND c.is_base;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_summary_recompute() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_summary_recompute() FROM PUBLIC;

CREATE TRIGGER trg_business_supplier_summary_summary AFTER UPDATE ON public.business_supplier_summary
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (NEW.total_due IS DISTINCT FROM OLD.total_due)) EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_reservation_transaction_summary AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_invoice_transaction_summary AFTER INSERT ON public.invoice_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_add_take_money_summary AFTER INSERT ON public.add_take_money
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_business_summary_recompute();
CREATE TRIGGER trg_expenditure_summary AFTER INSERT ON public.expenditure
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_business_summary_recompute();

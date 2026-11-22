-- 0011_base_currency_change_rule
--
-- RUNS ON: both
-- WHAT:    fn_currency_lock_fields no longer locks the base currency as soon as anything is saved:
--          its code and decimal places can be corrected, like any currency, until a payment, a
--          supplier payment, an expense, a cash in / out, an invoice or an exchange rate uses it.
-- WHY:     BASE CURRENCY CHANGE RULE (owner's decision 2026-11-22). Prices and costs do not block
--          it; the owner enters them again after a correction.
-- MATCHES: sql/triggers/fn_currency_lock_fields.sql

CREATE OR REPLACE FUNCTION public.fn_currency_lock_fields()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  PERFORM 1 FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.invoice WHERE id_business = NEW.id_business AND id_currency = NEW.id)
  OR EXISTS (SELECT 1 FROM public.exchange_rate WHERE id_business = NEW.id_business
               AND NEW.id IN (id_currency_from, id_currency_to)) THEN
    PERFORM public.fn_raise('CURRENCY_LOCKED',
      pg_catalog.format('currency %s.%s: code and decimal places cannot change once it is used', NEW.id_business, OLD.code),
      'currency', NEW.id);
  END IF;
  RETURN NEW;
END
$$;

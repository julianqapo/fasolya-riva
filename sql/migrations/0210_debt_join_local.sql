-- 0210_debt_join_local
--
-- RUNS ON: local
-- WHAT:    trg_reservation_transaction_debt_join on the shop PC: a new debt on an app customer is saved only if the cloud said,
--          for this very save, that this customer joined this bill (app.bill_joins, set by the shop PC program).
-- WHY:     DEBT FROM JOIN RULE. The cloud checks it with its own trigger (0021), but the shop PC never checked it at all: who
--          joined a bill is known only on the cloud, and the step that asks was never built.
--          Example: in a hybrid restaurant a cashier put Ali's 50,000 bill on Sara's app account; Sara never sat there, and her
--          phone said she owes 50,000.
-- SAFE:    Checks new rows only; no row already saved is touched.
-- MATCHES: sql/triggers/fn_reservation_transaction_debt_join_local.sql, sql/tables/reservation_transaction.sql

CREATE FUNCTION public.fn_reservation_transaction_debt_join_local()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v_joins jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN RETURN NEW; END IF;
  v_joins := NULLIF(pg_catalog.current_setting('app.bill_joins', true), '')::jsonb;
  -- nobody asked the cloud about this bill in this transaction: never saved on a guess
  IF v_joins IS NULL OR (v_joins ->> 'id_reservation')::bigint IS DISTINCT FROM NEW.id_reservation THEN
    PERFORM public.fn_raise('DEBT_NEEDS_INTERNET', 'who joined this bill is known only on the cloud', 'reservation', NEW.id_reservation);
  END IF;
  IF NOT COALESCE((v_joins -> 'customers') ? v_app::text, false) THEN
    PERFORM public.fn_raise('DEBT_NEEDS_JOIN', 'this app customer did not join this bill', 'business_customer', NEW.id_business_customer);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join_local() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join_local() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_debt_join BEFORE INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (NEW.type = 'debt' AND NEW.amount > 0 AND NEW.id_reversed_transaction IS NULL)
  EXECUTE FUNCTION public.fn_reservation_transaction_debt_join_local();

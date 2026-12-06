-- 0237_debt_requests_shop_pc
--
-- RUNS ON: local
-- WHAT:    DEBT CONFIRMED FIRST RULE on the shop PC: fn_debt_request_read reads the debt requests the shop PC program got
--          from the cloud for this one call (read_bill_debts, in app.bill_debts; DEBT_NEEDS_INTERNET when there is none for
--          this bill), and the debt guard checks a debt on a customer with the app against it as the cloud does (replaces
--          the check of who joined, app.bill_joins).
-- WHY:     Debt requests live on the cloud only; a hybrid bill is closed on the shop PC.
-- SAFE:    A new internal function and a replaced trigger function.
-- MATCHES: sql/rpc/fn_debt_request_read_local.sql; sql/triggers/fn_reservation_transaction_debt_join_local.sql
-- rpc/fn_debt_request_read_local.sql
CREATE FUNCTION public.fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v jsonb := NULLIF(pg_catalog.current_setting('app.bill_debts', true), '')::jsonb;
BEGIN
  IF v IS NULL OR (v ->> 'id_reservation')::bigint IS DISTINCT FROM p_id_reservation THEN
    PERFORM public.fn_raise('DEBT_NEEDS_INTERNET', 'the debts the customers confirmed are known only on the cloud', 'reservation', p_id_reservation);
  END IF;
  RETURN (SELECT r FROM pg_catalog.jsonb_array_elements(COALESCE(v -> 'requests', '[]'::jsonb)) r
           WHERE (r ->> 'id')::bigint = p_id_debt_request LIMIT 1);
END
$$;
ALTER FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) FROM PUBLIC;

-- triggers/fn_reservation_transaction_debt_join_local.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_debt_join_local()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN
    IF NEW.id_debt_request IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt goes only on the account of the customer who confirmed it', 'debt_request', NEW.id_debt_request);
    END IF;
    RETURN NEW;
  END IF;
  -- a customer with the app owes only what they confirmed (DEBT CONFIRMED FIRST RULE, 0235)
  IF NEW.id_debt_request IS NULL THEN
    PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: they confirm the debt first', 'business_customer', NEW.id_business_customer);
  END IF;
  v := public.fn_debt_request_read(NEW.id_business, NEW.id_reservation, NEW.id_debt_request);
  IF v IS NULL OR (v ->> 'id_customer')::uuid IS DISTINCT FROM v_app THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt request for this customer on this bill', 'debt_request', NEW.id_debt_request);
  END IF;
  IF v ->> 'status' IS DISTINCT FROM 'confirmed' THEN
    PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt', 'debt_request', NEW.id_debt_request);
  END IF;
  IF (v ->> 'amount')::bigint IS DISTINCT FROM NEW.amount
     OR NOT EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency AND is_base) THEN
    PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', 'the customer confirmed another amount', 'debt_request', NEW.id_debt_request);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join_local() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join_local() FROM PUBLIC;


-- fn_debt_request_guard() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DEBT CONFIRMED FIRST RULE, held by the table (DATABASE IS THE GATE RULE, 0235): a new request is 'pending', on a
--           seat that is still at an open bill; a request only moves forward (pending → confirmed / denied / removed /
--           closed; confirmed → used / removed / closed; denied → removed; removed or closed → used only if the customer
--           had confirmed it, the hybrid case where the shop PC closed the bill before the cloud heard of it); what was
--           asked (the seat, the staff member, the amount, when) never changes; a name and a phone are set only by the
--           confirmation and may only be erased afterwards; the name a request is confirmed with is the customer's own
--           (0289: an account with no name yet confirms nothing, NAME_REQUIRED). Why: a function that forgot one check could
--           otherwise confirm a request for the customer, or turn a denied debt into a used one, or put "App customer" on
--           the books of a place that must call someone by name.
-- KIND:     GUARD
-- ATTACHED: trg_debt_request_guard BEFORE INSERT OR UPDATE ON debt_request FOR EACH ROW
-- TABLES:   join_table, reservation, customer (read)
-- LOCKS:    none (the callers lock the bill first)
-- ERRORS:   INVALID_VALUE, CUSTOMER_LEFT, BILL_CLOSED, NAME_REQUIRED.

CREATE FUNCTION public.fn_debt_request_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'pending' OR NEW.name IS NOT NULL OR NEW.phone_number IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a debt request starts unanswered', 'debt_request', NEW.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.join_table j WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND j.is_discharged) THEN
      PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', NEW.id_join_table);
    END IF;
    IF EXISTS (SELECT 1 FROM public.join_table j JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation
                WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND r.is_discharged) THEN
      PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'join_table', NEW.id_join_table);
    END IF;
    RETURN NEW;
  END IF;
  IF (NEW.id_business, NEW.id, NEW.id_join_table, NEW.id_staff, NEW.amount, NEW.created_at)
     IS DISTINCT FROM (OLD.id_business, OLD.id, OLD.id_join_table, OLD.id_staff, OLD.amount, OLD.created_at)
     OR NEW.confirmed_at IS DISTINCT FROM OLD.confirmed_at AND NOT (OLD.status = 'pending' AND NEW.status = 'confirmed')
     OR NEW.status IS DISTINCT FROM OLD.status AND NOT (
          (OLD.status = 'pending' AND NEW.status IN ('confirmed', 'denied', 'removed', 'closed'))
       OR (OLD.status = 'confirmed' AND NEW.status IN ('used', 'removed', 'closed'))
       OR (OLD.status = 'denied' AND NEW.status = 'removed')
       OR (OLD.status IN ('removed', 'closed') AND NEW.status = 'used' AND OLD.confirmed_at IS NOT NULL))
     -- a name and a phone come only with the confirmation; afterwards they may only be erased
     OR (NEW.name IS DISTINCT FROM OLD.name AND NEW.name IS NOT NULL OR NEW.phone_number IS DISTINCT FROM OLD.phone_number AND NEW.phone_number IS NOT NULL)
        AND NOT (OLD.status = 'pending' AND NEW.status = 'confirmed') THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('a debt request does not go from %s to %s this way', OLD.status, NEW.status), 'debt_request', OLD.id);
  END IF;
  IF OLD.status = 'pending' AND NEW.status = 'confirmed' AND NOT EXISTS (
       SELECT 1 FROM public.join_table j JOIN public.customer c ON c.id = j.id_customer
        WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND NULLIF(pg_catalog.btrim(c.name), '') = NEW.name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'a debt is confirmed with the customer''s own name', 'debt_request', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_debt_request_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_guard() FROM PUBLIC;

CREATE TRIGGER trg_debt_request_guard BEFORE INSERT OR UPDATE ON public.debt_request
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_request_guard();

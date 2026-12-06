-- fn_reservation_print_wait() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  BILL PRINT RULE (owner, 2026-12-06): the bill waits for the bills printer when someone asks for it, and the
--           receipt when the bill closes; the shop PC prints what waits (fn_bill_prints) and clears it (mark_bill_printed).
--           - asked (bill_requested_at from empty to set) on an open bill with something on it → bill_print_at = now
--           - nobody asks any more (paid in full, the waiter cleared it) → bill_print_at back to NULL, unprinted: nobody waits
--             for it
--           - closed with something on it → bill_print_at NULL, receipt_print_at = now
--           Only when the business has a bills printer (printer.prints_bills): without one nothing waits, so switching one
--           on later never prints last month's bills.
--           Held by the table, so every way a bill is asked for or closed (the waiter, the customer's app, an approved
--           order, a correction) prints the same (DATABASE IS THE GATE RULE).
--           Why: the customer sees on paper how much to pay, and keeps on paper what they paid. Example: table 4 asks for
--           the bill in the app; the counter's printer prints it at once and the waiter brings it.
--           The cloud copy of a hybrid business is left alone: there a customer's ask changes bill_requested_at only
--           (SYNC LOCK GUARD exception), the shop PC applies the ask on its own copy (apply_bill_request) and this trigger
--           runs there.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE (it fills the row's own print waits)
-- ATTACHED: trg_reservation_print_wait BEFORE UPDATE ON reservation FOR EACH ROW, skipping sync pushes (the pushed row already
--           carries the shop's waits). Its name sorts after trg_reservation_clear_bill_request, so it sees a request that one
--           just cleared.
-- TABLES:   printer, business (read)
-- LOCKS:    none (the row being updated is already locked; the printer is a setting read once)
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_print_wait()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_closing boolean := NEW.is_discharged AND NOT OLD.is_discharged;
        v_asked boolean := NOT NEW.is_discharged AND OLD.bill_requested_at IS NULL AND NEW.bill_requested_at IS NOT NULL;
        v_unasked boolean := NOT NEW.is_discharged AND OLD.bill_requested_at IS NOT NULL AND NEW.bill_requested_at IS NULL;
BEGIN
  IF NOT (v_closing OR v_asked OR v_unasked) THEN RETURN NEW; END IF;
  -- "not local" means cloud (fn_mirror_guard): the cloud copy of a hybrid business is the shop PC's to decide
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND EXISTS (SELECT 1 FROM public.business WHERE id = NEW.id_business AND sync_type = 'hybrid') THEN
    RETURN NEW;
  END IF;
  IF v_unasked THEN
    NEW.bill_print_at := NULL;
  ELSIF v_closing THEN
    NEW.bill_print_at := NULL;
    IF NEW.total > 0 AND EXISTS (SELECT 1 FROM public.printer WHERE id_business = NEW.id_business AND prints_bills) THEN
      NEW.receipt_print_at := pg_catalog.now();
    END IF;
  ELSIF NEW.total > 0 AND EXISTS (SELECT 1 FROM public.printer WHERE id_business = NEW.id_business AND prints_bills) THEN
    NEW.bill_print_at := COALESCE(NEW.bill_print_at, pg_catalog.now());
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_print_wait() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_print_wait() FROM PUBLIC;
CREATE TRIGGER trg_reservation_print_wait BEFORE UPDATE ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_print_wait();

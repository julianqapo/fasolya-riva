-- fn_reservation_clear_bill_request() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  "Wants bill" ends when the bill is paid in full or closed: bill_requested_at back to NULL, so the Floor never
--           shows a paid table as still waiting (owner, 2026-11-27). Held by the table, so no payment, close, correction or
--           sync push can leave it set (DATABASE IS THE GATE RULE).
--           Why: the cashier takes the money at the counter; table 3 must stop showing "Wants bill" without anyone
--           tapping anything.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_clear_bill_request BEFORE UPDATE ON reservation FOR EACH ROW, ENABLE ALWAYS (sync pushes too:
--           a bill closed on the shop computer clears it on the cloud copy as well)
-- TABLES:   none (the row itself)
-- LOCKS:    none (the row being updated is already locked)
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_clear_bill_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- paid in full means something was ordered and all of it is settled; an empty bill keeps its request
  IF NEW.bill_requested_at IS NOT NULL AND (NEW.is_discharged OR (NEW.final_total > 0 AND NEW.paid >= NEW.final_total)) THEN
    NEW.bill_requested_at := NULL;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_clear_bill_request() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_clear_bill_request() FROM PUBLIC;
CREATE TRIGGER trg_reservation_clear_bill_request BEFORE UPDATE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_clear_bill_request();
ALTER TABLE public.reservation ENABLE ALWAYS TRIGGER trg_reservation_clear_bill_request;

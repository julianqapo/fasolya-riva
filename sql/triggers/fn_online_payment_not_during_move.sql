-- fn_online_payment_not_during_move() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 11 (0307), held by the table (DATABASE IS THE GATE RULE): no new online payment try
--           while the business moves between the cloud and its shop PC (business_sync.switch_requested_to set).
--           start_online_payment refuses first with the same code; this holds it for any future way of starting one.
--           Why: the move waits only for the tries it can count; a try that began after the count would reach no bill. Example:
--           a later "Pay a deposit" function that forgot the check would start Sara's 18,000 while Riva's shop PC is locked.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_online_payment_not_during_move BEFORE INSERT ON customer_online_payment FOR EACH ROW
-- TABLES:   business_sync (read), filtered by NEW.id_business
-- LOCKS:    the business lock (pg_advisory_xact_lock(NEW.id_business), the one request_mode_switch takes; already held when
--           start_online_payment inserts), so a request never lands between the read and the insert
-- ERRORS:   PAYMENTS_PAUSED when a move is requested for the business

CREATE FUNCTION public.fn_online_payment_not_during_move()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(NEW.id_business);
  IF (SELECT switch_requested_to FROM public.business_sync WHERE id_business = NEW.id_business) IS NOT NULL THEN
    PERFORM public.fn_raise('PAYMENTS_PAUSED', 'this place is moving between the cloud and its shop PC; pay the cashier', 'business_sync', NEW.id_business);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_not_during_move() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_not_during_move() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_not_during_move BEFORE INSERT ON public.customer_online_payment
  FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_not_during_move();

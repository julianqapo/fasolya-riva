-- fn_online_payment_ref_in_time() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 7 (0317, 0361), held by the table (DATABASE IS THE GATE RULE): a try gets the
--           provider's id (its page) only while it still holds its bill (fn_online_payment_holds: a minute without an id), and,
--           for a try that pays a bill (not a debt), only while the bill's money still covers it (0361): its final_total less
--           what it shows paid less every try on its way (fn_bill_online_amounts' pending, this one included) is not below 0.
--           Checked under the bill's lock, the one start_online_payment holds while it counts the tries on their way.
--           set_online_payment_ref refuses the first with the same code; this holds both for any way of saving the id.
--           Why: after that minute someone else at the table may be paying the same money. Example: a later function that
--           forgot the check would give Sara Qi Card's page for 48,000 at 21:02, while Ali pays the same 48,000.
--           Why the money too, under the lock (0361): the minute was counted from the time Sara's save began, so a save that
--           began at 59.9 seconds and waited while Ali's Pay full started at 60.1 (Sara's try no longer holding then) still
--           gave Sara her page: both paid 48,000, and the cashier gave 48,000 back. It also refuses a page once the cashier
--           took the money meanwhile, so nobody pays twice.
--           Not for a debt's try: only its customer pays it, and a debt paid at the cashier meanwhile goes to Corrections
--           (fn_take_online_debt_payment).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref ON customer_online_payment FOR EACH ROW
-- TABLES:   reservation, and through fn_bill_online_amounts customer_online_payment, reservation_transaction, business,
--           reservation_order, business_payment_gateway (read)
-- LOCKS:    the try's bill (FOR UPDATE), after the try (locked by its writer): the order finish_online_payment keeps
-- ERRORS:   PAYMENT_TRY_FAILED when the id comes to a try that no longer holds its bill, or whose bill no longer has the money

CREATE FUNCTION public.fn_online_payment_ref_in_time()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r record; v_pending numeric;
BEGIN
  IF NEW.provider_ref IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.provider_ref IS NULL) THEN
    IF NOT public.fn_online_payment_holds(NULL, CASE WHEN TG_OP = 'INSERT' THEN NEW.created_at ELSE OLD.created_at END) THEN
      PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', NEW.id);
    END IF;
    IF NEW.status = 'pending' AND NEW.id_business_customer IS NULL THEN
      SELECT final_total, paid INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
      -- an update: the row as it was holds the bill, so it is counted already; an insert is not in the table yet
      v_pending := (public.fn_bill_online_amounts(NEW.id_business, NEW.id_reservation, NEW.id_customer) ->> 'pending')::numeric
                   + CASE WHEN TG_OP = 'INSERT' THEN NEW.amount ELSE 0 END;
      IF r.final_total - r.paid - v_pending < 0 THEN
        PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'the bill''s money is paid or being paid by someone else: no page for this try, tap again',
          'customer_online_payment', NEW.id);
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_ref_in_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_ref_in_time() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref ON public.customer_online_payment
  FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_ref_in_time();

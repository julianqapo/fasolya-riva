-- fn_online_payment_ref_in_time() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  ONLINE PAYMENT GATEWAY RULE point 7 (0317), held by the table (DATABASE IS THE GATE RULE): a try gets the provider's
--           id (its page) only while it still holds its bill (fn_online_payment_holds: a minute without an id).
--           set_online_payment_ref refuses first with the same code; this holds it for any future way of saving the id.
--           Why: after that minute someone else at the table may be paying the same money. Example: a later function that
--           forgot the check would give Sara Qi Card's page for 48,000 at 21:02, while Ali pays the same 48,000.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref ON customer_online_payment FOR EACH ROW
-- TABLES:   none (the row itself)
-- LOCKS:    none: the row being written is locked by its writer
-- ERRORS:   PAYMENT_TRY_FAILED when the id comes to a try that no longer holds its bill

CREATE FUNCTION public.fn_online_payment_ref_in_time()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.provider_ref IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.provider_ref IS NULL)
     AND NOT public.fn_online_payment_holds(NULL, CASE WHEN TG_OP = 'INSERT' THEN NEW.created_at ELSE OLD.created_at END) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_online_payment_ref_in_time() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_ref_in_time() FROM PUBLIC;

CREATE TRIGGER trg_online_payment_ref_in_time BEFORE INSERT OR UPDATE OF provider_ref ON public.customer_online_payment
  FOR EACH ROW EXECUTE FUNCTION public.fn_online_payment_ref_in_time();

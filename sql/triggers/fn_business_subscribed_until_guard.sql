-- fn_business_subscribed_until_guard() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  DATABASE IS THE GATE RULE for the SUBSCRIPTION RULE: business.subscribed_until always equals the end of the
--           business's latest month in business_subscription that is not reversed (0121). Any other value is refused, whoever writes it, so the paid
--           time can only grow through a real row (a payment or the free month).
--           Example: a future settings function that copies a whole business row by mistake, or a hand-typed UPDATE,
--           sets Riva's paid time to 2030; without this, the cloud would serve her for free for years.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_business_subscribed_until_guard BEFORE UPDATE ON business FOR EACH ROW WHEN subscribed_until changes;
--           trg_business_subscribed_until_insert BEFORE INSERT ON business FOR EACH ROW WHEN subscribed_until is set
-- TABLES:   business_subscription (read), filtered by the row's own id
-- LOCKS:    none of its own: its only writer (trg_business_subscription_apply) runs under the business row lock
-- ERRORS:   SUBSCRIPTION_LOCKED.

CREATE FUNCTION public.fn_business_subscribed_until_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.subscribed_until IS DISTINCT FROM (SELECT pg_catalog.max(expire_at) FROM public.business_subscription
                                             WHERE id_business = NEW.id AND reversed_at IS NULL) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_LOCKED',
      pg_catalog.format('business %s: the paid time changes only with a subscription row', NEW.id), 'business', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_subscribed_until_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscribed_until_guard() FROM PUBLIC;
CREATE TRIGGER trg_business_subscribed_until_guard BEFORE UPDATE ON public.business
  FOR EACH ROW WHEN (OLD.subscribed_until IS DISTINCT FROM NEW.subscribed_until)
  EXECUTE FUNCTION public.fn_business_subscribed_until_guard();
CREATE TRIGGER trg_business_subscribed_until_insert BEFORE INSERT ON public.business
  FOR EACH ROW WHEN (NEW.subscribed_until IS NOT NULL)
  EXECUTE FUNCTION public.fn_business_subscribed_until_guard();

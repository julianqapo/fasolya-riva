-- fn_business_subscription_period() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  SUBSCRIPTION RULE, held by the table (DATABASE IS THE GATE RULE): sets the dates of every new month itself, so no
--           caller can choose them. If the business still has paid time (business.subscribed_until later than now), the
--           new month starts where that time ends; otherwise it starts now. It ends one calendar month later.
--           Example: Riva signs up on 25 Nov (free until 25 Dec) and pays on 20 Dec: paid until 25 Jan. Adam's time ended
--           on 3 Mar and he pays on 10 Mar: paid until 10 Apr (he does not pay for the days he could not use).
--           A start on the 31st: 31 Jan + 1 month = 28 Feb, then 28 Mar, 28 Apr, ... (owner's decision, 2026-11-25).
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE (sets starts_at, expire_at, created_at of the new row)
-- ATTACHED: trg_business_subscription_period BEFORE INSERT ON business_subscription FOR EACH ROW
-- TABLES:   business (read subscribed_until, locked), filtered by the row's own id_business
-- LOCKS:    the business row FOR UPDATE (after the business lock its caller holds), so two payments at the same second
--           chain one after the other instead of both starting from the same old end.
-- ERRORS:   NOT_FOUND (no such business).

CREATE FUNCTION public.fn_business_subscription_period()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_until timestamptz;
BEGIN
  SELECT subscribed_until INTO v_until FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', NEW.id_business), 'business', NEW.id_business);
  END IF;
  NEW.starts_at := GREATEST(v_until, pg_catalog.now());   -- GREATEST skips NULL: a business with no month yet starts now
  NEW.expire_at := NEW.starts_at + interval '1 month';
  NEW.created_at := pg_catalog.now();
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_subscription_period() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_period() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_period BEFORE INSERT ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_period();

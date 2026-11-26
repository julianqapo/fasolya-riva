-- fn_business_subscription_reversal_only() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  business_subscription is a list of receipts: no row is ever deleted, and the only change ever allowed is
--           marking a paid month reversed once, after a lost chargeback (SUBSCRIPTION RULE point 8, 0121): reversed_at
--           and reversal_ref go from empty to set, and nothing else in the row changes. Replaces fn_raise_immutable on
--           this table (0114 to 0120), which refused every change.
--           Why: the receipts are the price history and the proof of what was paid; only a bank taking the money back
--           may take a month away. Example: a bug that "reverses" a month by moving its dates, or clears a reversal,
--           would hand Adam a month his bank already refunded him.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     GUARD
-- ATTACHED: trg_business_subscription_immutable BEFORE UPDATE OR DELETE ON business_subscription, FOR EACH ROW
-- TABLES:   none besides the row
-- LOCKS:    none (reverse_subscription_payment locks the row first)
-- ERRORS:   APPEND_ONLY (a delete, or any other change).

CREATE FUNCTION public.fn_business_subscription_reversal_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' OR OLD.reversed_at IS NOT NULL OR NEW.reversed_at IS NULL
     OR (pg_catalog.to_jsonb(NEW) - 'reversed_at' - 'reversal_ref') IS DISTINCT FROM (pg_catalog.to_jsonb(OLD) - 'reversed_at' - 'reversal_ref') THEN
    PERFORM public.fn_raise('APPEND_ONLY',
      pg_catalog.format('business_subscription is a list of receipts: %s is not allowed, only marking a paid month reversed once', TG_OP),
      'business_subscription', OLD.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_subscription_reversal_only() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_reversal_only() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_immutable BEFORE UPDATE OR DELETE ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_reversal_only();

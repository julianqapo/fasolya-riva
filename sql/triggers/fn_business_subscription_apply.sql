-- fn_business_subscription_apply() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  SUBSCRIPTION RULE: copies a new month's end into business.subscribed_until, the cache the write gate reads
--           (fn_require_subscription, apply_sync_batch). Its only writer (CLAUDE.md, Database rules 5), held by
--           trg_business_subscribed_until_guard. Why a cache: the gate runs on every new bill, product and sync push; one
--           column of a row already read is cheaper than searching the months, and it lets a function on both servers
--           read the rule without touching this cloud-only table.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_business_subscription_apply AFTER INSERT ON business_subscription FOR EACH ROW
-- TABLES:   business (update subscribed_until), filtered by the row's own id_business
-- LOCKS:    the business row, already locked by trg_business_subscription_period
-- ERRORS:   none of its own (trg_business_subscribed_until_guard checks the value).

CREATE FUNCTION public.fn_business_subscription_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- months follow one another (the period trigger and the no-overlap rule), so the newest month ends last
  UPDATE public.business SET subscribed_until = NEW.expire_at WHERE id = NEW.id_business;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_subscription_apply() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_apply() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_apply AFTER INSERT ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_apply();

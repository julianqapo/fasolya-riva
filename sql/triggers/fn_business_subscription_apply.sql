-- fn_business_subscription_apply() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  SUBSCRIPTION RULE: copies the end of the latest month not reversed into business.subscribed_until (a new
--           month, or a month reversed after a lost chargeback, 0121), the cache the write gate reads
--           (fn_require_subscription, apply_sync_batch). Its only writer (CLAUDE.md, Database rules 5), held by
--           trg_business_subscribed_until_guard. Why a cache: the gate runs on every new bill, product and sync push; one
--           column of a row already read is cheaper than searching the months, and it lets a function on both servers
--           read the rule without touching this cloud-only table.
-- ACCESS:   SECURITY DEFINER, owner fasolya_api, SET search_path = ''. Never granted.
-- KIND:     COMPUTE
-- ATTACHED: trg_business_subscription_apply AFTER INSERT OR UPDATE OF reversed_at ON business_subscription FOR EACH ROW
-- TABLES:   business (update subscribed_until), filtered by the row's own id_business
-- LOCKS:    the business row, already locked by trg_business_subscription_period (a new month) or by
--           reverse_subscription_payment (a reversal)
-- ERRORS:   none of its own (trg_business_subscribed_until_guard checks the value).

CREATE FUNCTION public.fn_business_subscription_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- the latest end among the months not reversed (0121); NULL when every paid month was reversed and no free month is left
  UPDATE public.business
     SET subscribed_until = (SELECT pg_catalog.max(expire_at) FROM public.business_subscription
                              WHERE id_business = NEW.id_business AND reversed_at IS NULL)
   WHERE id = NEW.id_business;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_subscription_apply() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_apply() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_apply AFTER INSERT OR UPDATE OF reversed_at ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_apply();

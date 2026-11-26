-- 0121_chargeback_ends_month
--
-- RUNS ON: cloud
-- WHAT:    SUBSCRIPTION RULE point 8: no refunds, but a lost chargeback ends its month.
--          - business_subscription gets reversed_at and reversal_ref (a CHECK and a UNIQUE on them, NOT VALID: SAFE
--            CONSTRAINT RULE; every existing row has both empty, so none breaks them);
--          - its no-overlap rule now leaves reversed months out, so the next payment can start at once;
--          - its append-only guard becomes fn_business_subscription_reversal_only: still no delete, and the one change
--            allowed is marking a paid month reversed once;
--          - business.subscribed_until is the end of the latest month not reversed (the apply trigger also runs when a
--            month is reversed, and the guard checks the same);
--          - reverse_subscription_payment, granted only to the billing role, called on Stripe's "dispute lost" message.
-- WHY:     Owner's decision, 2026-11-25. Example: Adam pays on 3 March, his bank takes the money back, and Stripe closes
--          the dispute as lost; his café's paid time goes back to 3 March, so the cloud takes no new orders until he
--          pays again.
-- MATCHES: sql/tables/business_subscription.sql, sql/triggers/fn_business_subscription_reversal_only.sql,
--          fn_business_subscription_apply.sql, fn_business_subscribed_until_guard.sql, fn_raise_immutable.sql (header),
--          sql/rpc/reverse_subscription_payment.sql; sql/RULES.md SUBSCRIPTION RULE

ALTER TABLE public.business_subscription ADD COLUMN reversed_at timestamptz NULL;
ALTER TABLE public.business_subscription ADD COLUMN reversal_ref varchar(255) NULL;
ALTER TABLE public.business_subscription ADD CONSTRAINT business_subscription_reversal_ref_key UNIQUE (reversal_ref);
ALTER TABLE public.business_subscription ADD CONSTRAINT business_subscription_reversal_check CHECK ((reversed_at IS NULL) = (reversal_ref IS NULL)
  AND (reversed_at IS NULL OR payment_ref IS NOT NULL) AND pg_catalog.btrim(COALESCE(reversal_ref, 'x')) <> '') NOT VALID;
-- the same rule among the months not reversed (a narrower rule: every row that kept the old one keeps this one)
ALTER TABLE public.business_subscription DROP CONSTRAINT business_subscription_no_overlap;
ALTER TABLE public.business_subscription ADD CONSTRAINT business_subscription_no_overlap
  EXCLUDE USING gist (id_business WITH =, tstzrange(starts_at, expire_at) WITH &&) WHERE (reversed_at IS NULL);

DROP TRIGGER trg_business_subscription_immutable ON public.business_subscription;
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

DROP TRIGGER trg_business_subscription_apply ON public.business_subscription;
CREATE OR REPLACE FUNCTION public.fn_business_subscription_apply()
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

CREATE OR REPLACE FUNCTION public.fn_business_subscribed_until_guard()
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

CREATE FUNCTION public.reverse_subscription_payment(p_payment_ref text, p_reversal_ref text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_subscription%ROWTYPE; v_biz bigint;
BEGIN
  IF pg_catalog.btrim(COALESCE(p_payment_ref, '')) = '' OR pg_catalog.char_length(p_payment_ref) > 255
     OR pg_catalog.btrim(COALESCE(p_reversal_ref, '')) = '' OR pg_catalog.char_length(p_reversal_ref) > 255 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment id and a dispute id of 1 to 255 characters', 'business_subscription', NULL);
  END IF;
  SELECT id_business INTO v_biz FROM public.business_subscription WHERE payment_ref = p_payment_ref;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no month was paid with this payment id', 'business_subscription', NULL); END IF;
  PERFORM public.fn_block_on_lockdown(v_biz);
  PERFORM 1 FROM public.business WHERE id = v_biz FOR UPDATE;
  SELECT * INTO s FROM public.business_subscription WHERE id_business = v_biz AND payment_ref = p_payment_ref FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.business_subscription WHERE reversal_ref = p_reversal_ref AND id <> s.id) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this dispute id was already used for another payment', 'business_subscription', s.id);
  END IF;
  IF s.reversed_at IS NULL THEN   -- the same message again finds it already reversed and changes nothing
    UPDATE public.business_subscription SET reversed_at = pg_catalog.now(), reversal_ref = p_reversal_ref
     WHERE id_business = v_biz AND id = s.id
    RETURNING * INTO s;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', s.id, 'reversed_at', s.reversed_at,
    'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = v_biz));
END
$$;
ALTER FUNCTION public.reverse_subscription_payment(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.reverse_subscription_payment(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.reverse_subscription_payment(text, text) TO fasolya_billing;

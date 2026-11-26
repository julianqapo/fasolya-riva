-- record_subscription_payment(p_id_business bigint, p_id_subscription_plan bigint, p_payment_ref text, p_amount bigint,
--   p_currency_code text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SUBSCRIPTION RULE: saves one paid month after the payment provider confirmed the payment. The cloud's billing
--            Edge Function calls it from Stripe's "paid" message (the owner's Stripe account in Canada, in US dollars,
--            owner's decision 2026-11-25). One payment = one month, in one transaction; the month's dates are set by the table itself
--            (trg_business_subscription_period) and copied to business.subscribed_until (trg_business_subscription_apply),
--            so the cloud works for the business again (sync, online orders, new bills) the moment this returns.
-- INPUTS:    p_id_business          the business that paid: written into the checkout by our own Edge Function when the
--                                   owner pressed "Pay", and read back from the provider's signed message (never from an app)
--            p_id_subscription_plan the plan the owner chose to pay for
--            p_payment_ref          the provider's own id of this payment (unique)
--            p_amount, p_currency_code  the money the provider says was paid, checked against the plan's price
-- OUTPUT:    {"id": the row, "starts_at", "expire_at"}. The same payment sent again returns the row it saved the first time.
-- TABLES:    business (read, through fn_block_on_lockdown), subscription_plan (read), business_subscription (insert, read)
-- LOCKS:     the business lock (fn_block_on_lockdown), then the business row (trg_business_subscription_period); the UNIQUE
--            payment_ref for a message sent twice at the same moment
-- CHECKS:    the business exists (NOT_FOUND) and is not closed (BUSINESS_CLOSED); a payment id (INVALID_VALUE), not already
--            used by another business (INVALID_VALUE); the plan exists (NOT_FOUND); the amount and currency are exactly the
--            plan's price (PAYMENT_MISMATCH: a partly paid or wrong-currency payment never buys a month)
-- CALLED BY: the billing Edge Function (cloud), only
-- ACCESS:    granted only to fasolya_billing (the billing Edge Function's database role), never to a login: a login could
--            send any business and any payment id and give itself a free month. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NOT_FOUND, BUSINESS_CLOSED, INVALID_VALUE, PAYMENT_MISMATCH

CREATE FUNCTION public.record_subscription_payment(p_id_business bigint, p_id_subscription_plan bigint, p_payment_ref text,
  p_amount bigint, p_currency_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_subscription%ROWTYPE; p public.subscription_plan%ROWTYPE;
BEGIN
  IF p_id_business IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'no business', 'business', NULL); END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  IF pg_catalog.btrim(COALESCE(p_payment_ref, '')) = '' OR pg_catalog.char_length(p_payment_ref) > 255 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment id of 1 to 255 characters', 'business_subscription', NULL);
  END IF;
  -- the provider sends its message again after a timeout: the second one returns the month the first one saved
  SELECT * INTO s FROM public.business_subscription WHERE payment_ref = p_payment_ref;
  IF FOUND THEN
    IF s.id_business <> p_id_business THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this payment id belongs to another business', 'business_subscription', NULL);
    END IF;
    RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at);
  END IF;
  SELECT * INTO p FROM public.subscription_plan WHERE id = p_id_subscription_plan;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('plan %s not found', p_id_subscription_plan), 'subscription_plan', p_id_subscription_plan);
  END IF;
  IF p_amount IS DISTINCT FROM p.fee OR p_currency_code IS DISTINCT FROM p.currency_code THEN
    PERFORM public.fn_raise('PAYMENT_MISMATCH', pg_catalog.format('paid %s %s, the plan costs %s %s', p_amount, p_currency_code, p.fee, p.currency_code),
      'subscription_plan', p.id);
  END IF;
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (p_id_business, p.id, p.fee, p.currency_code, p_payment_ref, pg_catalog.now(), pg_catalog.now())   -- dates: set by the table
  RETURNING * INTO s;
  RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at);
END
$$;
ALTER FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) TO fasolya_billing;

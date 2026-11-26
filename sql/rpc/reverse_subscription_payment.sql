-- reverse_subscription_payment(p_payment_ref text, p_reversal_ref text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   SUBSCRIPTION RULE point 8 (0121): there are no refunds, but a card owner's bank can take a payment back (a
--            chargeback). When Stripe closes the dispute as lost, the billing Edge Function calls this: the paid month of
--            that payment is marked reversed, and the business's paid time moves back to the end of its latest month that
--            is not reversed (trg_business_subscription_apply). Usually that is already past, so the cloud stops taking
--            new orders until the business pays again; a new payment then starts at once.
--            Stripe's message arriving twice reverses once (the same reversal returns the first result).
-- INPUTS:    p_payment_ref   Stripe's id of the payment that was taken back (the month's payment_ref)
--            p_reversal_ref  Stripe's id of the dispute
-- OUTPUT:    {"id": the month, "reversed_at": when, "subscribed_until": the business's paid time now}
-- TABLES:    business_subscription (lock, update), business (lock; updated by the apply trigger)
-- LOCKS:     the business lock (fn_block_on_lockdown), then the business row, then the month's row (FOR UPDATE)
-- CHECKS:    both ids of 1 to 255 characters (INVALID_VALUE); the payment exists (NOT_FOUND); the dispute id is not already
--            used for another payment (INVALID_VALUE); the business is not closed (BUSINESS_CLOSED)
-- CALLED BY: the billing Edge Function (cloud), only, on Stripe's "dispute closed, lost" message
-- ACCESS:    granted only to fasolya_billing (the billing Edge Function's database role), never to a login: a login could
--            take away a competitor's paid time.
-- ERRORS:    INVALID_VALUE, NOT_FOUND, BUSINESS_CLOSED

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

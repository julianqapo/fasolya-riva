-- set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text) RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 6: the payment provider (ZainCash, FastPay or Qi Card) accepted the start of a try and gave its own id for it; the
--            payment-gateway cloud function keeps it on the try, so the try can later be asked about (and a confirmation
--            that comes twice is the same payment: UNIQUE (id_business_payment_gateway, provider_ref)).
-- INPUTS:    p_id_business, p_id   the try (from start_online_payment's answer)
--            p_ref                 the provider's transaction id
-- OUTPUT:    none
-- TABLES:    customer_online_payment (update)
-- LOCKS:     the business lock (pg_advisory_xact_lock, 0435), then the try (FOR UPDATE), then its bill (FOR UPDATE, 0361;
--            the order finish_online_payment keeps), so a start on the same bill (start_online_payment holds the bill
--            while it counts the tries on their way) waits for this save, or this save for it
-- CHECKS:    the try exists in that business, still pending, with no id yet (NOT_FOUND, INVALID_VALUE); still holding its bill,
--            under a minute old (PAYMENT_TRY_FAILED, fn_online_payment_holds, 0317: the try is left as it is, holding nothing, and the
--            customer gets no page); an id of 1 to 100 characters (INVALID_VALUE)
--            Why: after that minute the try no longer holds the bill, so someone else at the table may be paying the same
--            money. Example: a slow database saves Qi Card's id for Sara's 48,000 at 21:02; Ali started paying the 48,000 at
--            21:01:30; with Sara's page too, both would pay and the cashier would give 48,000 back.
--            For a try that pays a bill, the bill's money must still cover it, under the bill's lock (PAYMENT_TRY_FAILED, held
--            by the table: trg_online_payment_ref_in_time, 0361). Why: the minute is counted from when this save began; a save
--            that began at 59.9 seconds and waited while Ali's Pay full started at 60.1 still gave Sara her page.
-- RECORD:    the try's provider_ref
-- CALLED BY: cloud/functions/payment-gateway (action "start"), as the role fasolya_payments
-- ACCESS:    granted only to fasolya_payments. SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NOT_FOUND, INVALID_VALUE, PAYMENT_TRY_FAILED

CREATE FUNCTION public.set_online_payment_ref(p_id_business bigint, p_id bigint, p_ref text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p record;
BEGIN
  IF p_ref IS NULL OR pg_catalog.char_length(p_ref) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the provider''s id is 1 to 100 characters', 'customer_online_payment', p_id);
  END IF;
  -- business lock first (0435): matches finish_online_payment (0407), bill writers and switch_step
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT status, provider_ref, created_at, id_reservation INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status <> 'pending' OR p.provider_ref IS NOT NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this try already has the provider''s id or is finished', 'customer_online_payment', p_id);
  END IF;
  -- the bill, after the try (0361): the table's guard counts its money under this lock
  PERFORM 1 FROM public.reservation WHERE id_business = p_id_business AND id = p.id_reservation FOR UPDATE;
  IF NOT public.fn_online_payment_holds(NULL, p.created_at) THEN
    PERFORM public.fn_raise('PAYMENT_TRY_FAILED', 'this try no longer holds the bill: no page for it, tap again', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET provider_ref = p_ref, updated_at = pg_catalog.now() WHERE id_business = p_id_business AND id = p_id;
END
$$;
ALTER FUNCTION public.set_online_payment_ref(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_online_payment_ref(bigint, bigint, text) TO fasolya_payments;

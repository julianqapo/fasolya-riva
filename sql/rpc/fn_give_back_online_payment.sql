-- fn_give_back_online_payment(p_id_business bigint, p_id bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10 (0303): an online payment that is on no bill (fn_late_online_payments) is
--            marked given back ('refunded'), once, after staff gave the customer their money back.
--            Why once: two tablets may tap Given back on the same payment; the second must not give the money twice.
--            Example: the cashier and the owner both see Sara's 18,000 under "Paid online, not on a bill"; the first tap marks it,
--            the second is told it was already given back.
-- INPUTS:    the business (from its caller's login), the payment
-- OUTPUT:    {"id", "amount", "id_currency", "provider"}
-- TABLES:    customer_online_payment (lock, update), business, business_payment_gateway (read)
-- LOCKS:     the payment FOR UPDATE (LOCK BEFORE READ: a second tap waits, then finds it given back)
-- CHECKS:    the payment in this business (NOT_FOUND); not given back already (PAYMENT_ALREADY_GIVEN_BACK); paid, on no bill,
--            and on a hybrid business taken by its shop PC (PAYMENT_NOT_LATE: one on a bill or not paid has nothing to give back)
-- CALLED BY: give_back_online_payment, give_back_online_payment_server
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NOT_FOUND, PAYMENT_ALREADY_GIVEN_BACK, PAYMENT_NOT_LATE

CREATE FUNCTION public.fn_give_back_online_payment(p_id_business bigint, p_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE p record; v_mode text;
BEGIN
  SELECT * INTO p FROM public.customer_online_payment WHERE id_business = p_id_business AND id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such online payment', 'customer_online_payment', p_id);
  END IF;
  IF p.status = 'refunded' THEN
    PERFORM public.fn_raise('PAYMENT_ALREADY_GIVEN_BACK', 'this online payment was already given back', 'customer_online_payment', p_id);
  END IF;
  SELECT sync_type INTO v_mode FROM public.business WHERE id = p_id_business;
  IF p.status <> 'paid' OR p.id_reservation_transaction IS NOT NULL OR (p.taken_at IS NULL AND v_mode <> 'cloud') THEN
    PERFORM public.fn_raise('PAYMENT_NOT_LATE', 'only a paid online payment that is on no bill is given back', 'customer_online_payment', p_id);
  END IF;
  UPDATE public.customer_online_payment SET status = 'refunded', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id;
  RETURN pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency,
    'provider', (SELECT g.provider FROM public.business_payment_gateway g WHERE g.id_business = p_id_business AND g.id = p.id_business_payment_gateway));
END
$$;
ALTER FUNCTION public.fn_give_back_online_payment(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_give_back_online_payment(bigint, bigint) FROM PUBLIC;

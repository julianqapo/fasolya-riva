-- push_done(p_id_business bigint, p_id bigint, p_gone text[]) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   PUSH RULE point 5: the push sender marks a notification sent (a compare-and-set: only a row it claimed and
--            nobody marked yet), and forgets the devices the push service said no longer exist (hard delete, SOFT-DELETE
--            RULE: the address is gone), so nobody sends to them again.
-- INPUTS:    the row (p_id_business, p_id); the endpoints the push service answered "gone" (404 or 410) for, at most 500
-- OUTPUT:    true when this call marked it, false when it was already marked or never claimed
-- TABLES:    push_outbox (update), staff_push_subscription, customer_push_subscription (delete)
-- LOCKS:     the row (one UPDATE … WHERE sent_at IS NULL)
-- CHECKS:    the row and the list given; at most 500 endpoints (INVALID_VALUE)
-- CALLED BY: the push sender (cloud/functions/push-sender), through the cloud's own database connection
-- ACCESS:    never granted to any login. SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.push_done(p_id_business bigint, p_id bigint, p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_marked boolean;
BEGIN
  IF p_id_business IS NULL OR p_id IS NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which notification, and at most 500 gone devices', NULL, NULL);
  END IF;
  UPDATE public.push_outbox SET sent_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id AND sent_at IS NULL AND claimed_at IS NOT NULL;
  v_marked := FOUND;
  IF COALESCE(pg_catalog.cardinality(p_gone), 0) > 0 THEN
    DELETE FROM public.staff_push_subscription WHERE endpoint = ANY (p_gone);
    DELETE FROM public.customer_push_subscription WHERE endpoint = ANY (p_gone);
  END IF;
  RETURN v_marked;
END
$$;
ALTER FUNCTION public.push_done(bigint, bigint, text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_done(bigint, bigint, text[]) FROM PUBLIC;

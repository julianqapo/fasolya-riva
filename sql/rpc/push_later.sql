-- push_later(p_id_business bigint, p_id bigint, p_handled text[], p_gone text[]) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   PUSH RULE point 5 (0402): the push sender sent a notification to some of its devices, and the push service
--            answered "try later" (busy, or no answer in time) for others. The row is not marked sent: it stays claimed
--            and push_batch takes it again 2 minutes later. This function notes on the row the devices that need no
--            second try (they have it, were refused, are gone, or gave no answer twice: 0404), so the next try goes to the others only, and
--            forgets the devices the push service said no longer exist, as push_done does.
--            Why: push_done marked the whole row sent as soon as one device had it. Example: Sara has the app on her
--            phone and her tablet; "Your order is ready" reaches the tablet at home, the push service is busy for the
--            phone in her pocket, and the phone never rang.
-- INPUTS:    the row (p_id_business, p_id); p_handled: the endpoints not to try again for this row (at least one, as many
--            as the row has devices: no limit since 0403. Why: a row can go to more than 500 devices, every staff member's
--            of a large business; the 500 of 0402 refused it, nothing was noted, and all of them got it again every
--            2 minutes); p_gone: the endpoints the push service answered "gone" (404 or 410) for, at most 500
-- OUTPUT:    true when the row was noted, false when it is already sent or was never claimed
-- TABLES:    push_outbox (update sent_to), staff_push_subscription, customer_push_subscription (delete)
-- LOCKS:     the row (one UPDATE … WHERE sent_at IS NULL)
-- CHECKS:    the row and at least one handled endpoint given, none of them empty; at most 500 gone (INVALID_VALUE)
-- CALLED BY: the push sender (cloud/functions/push-sender), through the cloud's own database connection
-- ACCESS:    never granted to any login. SECURITY DEFINER, owner fasolya_api, SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.push_later(p_id_business bigint, p_id bigint, p_handled text[], p_gone text[])
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_noted boolean;
BEGIN
  IF p_id_business IS NULL OR p_id IS NULL OR COALESCE(pg_catalog.cardinality(p_handled), 0) < 1
     OR pg_catalog.array_position(p_handled, NULL) IS NOT NULL OR COALESCE(pg_catalog.cardinality(p_gone), 0) > 500 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which notification, at least one device that has it, and at most 500 gone devices', NULL, NULL);
  END IF;
  -- each address once, however often it is reported
  UPDATE public.push_outbox o
     SET sent_to = ARRAY(SELECT DISTINCT e FROM pg_catalog.unnest(o.sent_to || p_handled) AS e ORDER BY e)
   WHERE o.id_business = p_id_business AND o.id = p_id AND o.sent_at IS NULL AND o.claimed_at IS NOT NULL;
  v_noted := FOUND;
  IF COALESCE(pg_catalog.cardinality(p_gone), 0) > 0 THEN
    DELETE FROM public.staff_push_subscription WHERE endpoint = ANY (p_gone);
    DELETE FROM public.customer_push_subscription WHERE endpoint = ANY (p_gone);
  END IF;
  RETURN v_noted;
END
$$;
ALTER FUNCTION public.push_later(bigint, bigint, text[], text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_later(bigint, bigint, text[], text[]) FROM PUBLIC;

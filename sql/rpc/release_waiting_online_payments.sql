-- release_waiting_online_payments(p_tries jsonb) RETURNS void
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0369): the payment sweep gives back the tries its run listed but never asked
--            the provider about, because the run's time ran out (one run works at most 25 seconds): each is marked never asked
--            (customer_online_payment.asked_at empty), so the next run lists it first.
--            Why: list_waiting_online_payments marks every try it lists as asked, before the provider is asked; a run that
--            stopped after 40 of its 100 left the other 60 marked asked, and the oldest of them, at the end of the list again
--            the next time, were never really asked. Example: on a busy Friday Sara pays 30,000 IQD for table 4 with ZainCash at
--            20:50 and her phone dies; the sweep keeps marking her try asked without asking ZainCash, her friend pays the 30,000
--            again in cash, and at 23:30 the restaurant has to give Sara her 30,000 back.
--            A try the run did reach stays marked, also when its account gave no answer, so one account that is down never
--            keeps the others out (0360).
-- INPUTS:    p_tries   the tries not reached, as list_waiting_online_payments listed them: [{"id_business", "id", …}], at most 100
--                      (the other keys are not read)
-- OUTPUT:    none
-- TABLES:    customer_online_payment (update: asked_at)
-- LOCKS:     the tries it gives back, by the one UPDATE (a compare-and-set: only a try still pending changes); a try being
--            finished (finish_online_payment holds it) is waited for, and once finished it is left as it is
-- CHECKS:    a list of 0 to 100 tries, each with its business and id as whole numbers (INVALID_VALUE); a try that is no longer
--            pending, or not found, is skipped: the customer's own way back may have finished it meanwhile
-- RECORD:    the tries' asked_at, emptied
-- CALLED BY: cloud/functions/payment-sweep (sweep.ts, when its time runs out), as the role fasolya_payments
-- ACCESS:    granted only to fasolya_payments, never to logins (it reaches every business's tries). SECURITY DEFINER,
--            SET search_path = ''.
-- ERRORS:    INVALID_VALUE

CREATE FUNCTION public.release_waiting_online_payments(p_tries jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- two checks: the length and the items can be read only from a list
  IF p_tries IS NULL OR pg_catalog.jsonb_typeof(p_tries) <> 'array' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a list of at most 100 tries, each with its business and id', 'customer_online_payment', NULL);
  END IF;
  IF pg_catalog.jsonb_array_length(p_tries) > 100
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_tries) e
                 WHERE COALESCE(e ->> 'id_business', '') !~ '^[0-9]{1,18}$' OR COALESCE(e ->> 'id', '') !~ '^[0-9]{1,18}$') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a list of at most 100 tries, each with its business and id', 'customer_online_payment', NULL);
  END IF;
  UPDATE public.customer_online_payment p SET asked_at = NULL
    FROM pg_catalog.jsonb_to_recordset(p_tries) AS t(id_business bigint, id bigint)
   WHERE p.id_business = t.id_business AND p.id = t.id AND p.status = 'pending';
END
$$;
ALTER FUNCTION public.release_waiting_online_payments(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.release_waiting_online_payments(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.release_waiting_online_payments(jsonb) TO fasolya_payments;

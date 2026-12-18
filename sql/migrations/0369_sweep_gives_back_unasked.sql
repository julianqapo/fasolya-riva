-- 0369_sweep_gives_back_unasked
--
-- RUNS ON: cloud
-- WHAT:    ONLINE PAYMENT GATEWAY RULE point 9: the payment sweep gives back the tries its run listed but never asked the provider
--          about. release_waiting_online_payments (new, granted only to fasolya_payments) empties their asked_at, so the next
--          run lists them first; the payment sweep calls it when its 25 seconds run out (cloud/functions/payment-sweep/sweep.ts).
--          list_waiting_online_payments is unchanged: it still marks what it lists, so two runs never ask about one try at once.
-- WHY:     a run marked all 100 tries it listed as asked before asking any, and stopped after 25 seconds; the ones it never
--          reached stayed marked, and the oldest of them, at the end of the list again the next time, were never really asked.
--          Example: on a busy Friday Sara pays 30,000 IQD for table 4 with ZainCash at 20:50 and her phone dies; her try keeps
--          being marked asked without ZainCash being asked, her friend pays the 30,000 again in cash, and at 23:30 the sweep
--          finally hears "paid": the restaurant gives Sara her 30,000 back.
-- SAFE:    one new function, no table or saved row changes. Cloud only: the table is cloud only.
-- MATCHES: sql/rpc/release_waiting_online_payments.sql; sql/rpc/list_waiting_online_payments.sql (its header);
--          sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 9
-- TESTS:   sql_test/attack/96_payment_sweep.sql (PS06), shared/services/supabase/payment-gateway.int.test.ts

-- rpc/release_waiting_online_payments.sql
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

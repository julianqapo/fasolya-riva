-- fn_online_payment_due(p_created_at timestamptz, p_asked_at timestamptz) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 9 (0360): whether the payment sweep should ask the provider about a pending try
--            that has its page (provider_ref) now: 1 minute to 24 hours old, and never asked yet, or asked over 30 seconds ago
--            in its first hour (every run), over 9 minutes 30 seconds ago after it (every 10 minutes). The 30 seconds of room:
--            the runs are a minute apart and one lasts at most 25 seconds, so a run a few seconds late still finds it due.
--            Why from the last ask, not the try's age (replaced 0360: "its age in whole minutes ends in 0"): a try left out of a
--            full run waited for its next tenth minute, and with over 100 newer tries waiting it was never asked. Example: Sara's
--            40,000 paid at 21:00 on Qi Card, signal lost; on a busy Friday it stayed pending a whole day, on no bill.
--            Written once, here, so the list and the wake-up can never disagree.
-- INPUTS:    the try's created_at and asked_at (empty: never asked)
-- OUTPUT:    true when it should be asked now
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: list_waiting_online_payments, wake_payment_sweep
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_online_payment_due(p_created_at timestamptz, p_asked_at timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT p_created_at <= pg_catalog.now() - interval '1 minute' AND p_created_at > pg_catalog.now() - interval '24 hours'
     AND (p_asked_at IS NULL
          OR p_asked_at <= pg_catalog.now() - CASE WHEN p_created_at > pg_catalog.now() - interval '60 minutes'
                                                   THEN interval '30 seconds' ELSE interval '9 minutes 30 seconds' END)
$$;
ALTER FUNCTION public.fn_online_payment_due(timestamptz, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_due(timestamptz, timestamptz) FROM PUBLIC;

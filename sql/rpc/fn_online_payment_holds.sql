-- fn_online_payment_holds(p_provider_ref text, p_created_at timestamptz) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0317): whether a pending try still holds its bill, so nobody else at the table
--            pays the same money (start_online_payment, PAYMENT_WAITING) and a move between the cloud and the shop PC waits
--            for it (fn_online_payments_waiting): 15 minutes once the provider gave its page (provider_ref saved), 1 minute
--            before. set_online_payment_ref and trg_online_payment_ref_in_time give no page to a try that no longer holds.
--            Why 1 minute: a try whose start broke before its page (a database error, the function stopped halfway) held the
--            table for 15 minutes with nobody paying. Example: Sara's Pay full of 48,000 never reached Qi Card's page; for 15
--            minutes Ali read "Someone at your table is paying right now". A start takes about 20 seconds at most (each
--            provider call gives up after 10), so a minute is enough for one still running.
--            Why no page after it: the try stopped holding the bill, so someone else may already be paying the same money.
--            Example: Sara's save comes at 21:02; Ali started paying the 48,000 at 21:01:30; both would pay.
--            Written once, here, so the four places that ask can never disagree.
-- INPUTS:    the try's provider_ref (empty: the provider gave no page yet) and created_at
-- OUTPUT:    true while it holds
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: start_online_payment, fn_online_payments_waiting, set_online_payment_ref, fn_online_payment_ref_in_time
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_online_payment_holds(p_provider_ref text, p_created_at timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT p_created_at > pg_catalog.now() - CASE WHEN p_provider_ref IS NULL THEN interval '1 minute' ELSE interval '15 minutes' END
$$;
ALTER FUNCTION public.fn_online_payment_holds(text, timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_holds(text, timestamptz) FROM PUBLIC;

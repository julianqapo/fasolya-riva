-- fn_online_payment_step(p_provider text) RETURNS numeric
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 7 (0342): the smallest amount a provider can charge, the one rounding an online
--            payment has: Pay full and Pay mine go down to it, and a custom amount must be a whole number of it. Every other
--            amount (left, mine, the customer's own total) is exact. ZainCash, FastPay and Qi Card charge whole dinars (1); a
--            provider that charges in cents (USD, CAD) is added here with 0.01, and nothing else changes.
--            Why the provider and not the currency: a currency has no decimals setting (0244, MONEY IS A NUMBER RULE); what a
--            provider can charge is the provider's limit. Example: a bill of 7,502.5 IQD charges 7,502 with ZainCash, and the
--            0.5 stays on the bill; a bill of $9.547 would charge $9.54 with a cent provider.
-- INPUTS:    the provider's name (business_payment_gateway.provider)
-- OUTPUT:    the step; NULL for a name it does not know
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none
-- CALLED BY: fn_bill_online_amounts, start_online_payment, start_debt_payment
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_online_payment_step(p_provider text)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_provider IN ('zaincash', 'fastpay', 'qicard') THEN 1::numeric END
$$;
ALTER FUNCTION public.fn_online_payment_step(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payment_step(text) FROM PUBLIC;

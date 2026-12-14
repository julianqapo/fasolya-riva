-- fn_payment_gateway_settings_ok(p_provider text, p_settings jsonb) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE: whether a provider account's settings (what is not secret) have exactly the keys
--            that provider needs, each a short string. The table's own CHECK (business_payment_gateway_settings_check) and
--            save_payment_gateway use it, so the rule is one place.
--              zaincash: {"client_id"}: letters, digits, dot, dash, underscore, 8 to 100 characters
--              qicard:   {"terminal_id", "username"}: each 1 to 100 plain English letters, digits, spaces or signs (0315)
--              fastpay:  {"store_id"}: letters, digits, dot, dash, underscore, 3 to 64 characters (0299)
--            Why exact keys: a key the payment code does not read is a mistake that fails only at the customer's checkout,
--            and an extra key could carry what does not belong in the table (a secret pasted in the wrong field).
--            Why plain characters for Qi Card (0315): its terminal goes in a header and its username in a Basic login, which
--            carry nothing else, so another character never reached Qi Card and the owner read "the provider did not answer"
--            forever. Example: Riva's keyboard is Arabic and she types the terminal as ٢٣٧٩٨٤; now Settings turns it into
--            237984 before it is sent, and anything else is refused at once.
-- INPUTS:    p_provider   'zaincash', 'qicard' or 'fastpay'
--            p_settings   the settings object
-- OUTPUT:    true when they are right; false otherwise (also for an unknown provider or no object)
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    the above
-- CALLED BY: the CHECK on business_payment_gateway, save_payment_gateway
-- ACCESS:    internal, never granted. IMMUTABLE (a CHECK may use it). SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_payment_gateway_settings_ok(p_provider text, p_settings jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_typeof(p_settings) = 'object' AND CASE p_provider
    WHEN 'zaincash' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['client_id']
      AND pg_catalog.jsonb_typeof(p_settings -> 'client_id') = 'string'
      AND (p_settings ->> 'client_id') ~ '^[A-Za-z0-9._-]{8,100}$'
    WHEN 'qicard' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['terminal_id', 'username']
      AND pg_catalog.jsonb_typeof(p_settings -> 'terminal_id') = 'string' AND pg_catalog.jsonb_typeof(p_settings -> 'username') = 'string'
      AND (p_settings ->> 'terminal_id') ~ '^[ -~]{1,100}$' AND (p_settings ->> 'username') ~ '^[ -~]{1,100}$'
    WHEN 'fastpay' THEN
      (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_settings) k) = ARRAY['store_id']
      AND pg_catalog.jsonb_typeof(p_settings -> 'store_id') = 'string'
      AND (p_settings ->> 'store_id') ~ '^[A-Za-z0-9._-]{3,64}$'
    ELSE false END, false)
$$;
ALTER FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_payment_gateway_settings_ok(text, jsonb) FROM PUBLIC;

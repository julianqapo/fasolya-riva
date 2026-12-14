-- 0315_qicard_plain_characters
--
-- RUNS ON: cloud
-- WHAT:    A Qi Card account's terminal id and username hold only plain English letters, digits, spaces and signs
--          (fn_payment_gateway_settings_ok, which the table's own CHECK uses): before, any character but a control one.
--          The same in the payment-gateway function (gateway.ts) and on the Settings page, which turns Arabic and Persian
--          digits into 0-9 first.
-- WHY:     Code review, 2026-12-13 (owner: fix). The terminal goes in a header and the username in a Basic login, which carry
--          nothing else: the request failed before it left, and the owner was told "The provider did not answer. Try again in
--          a minute." forever. Example: Riva types the terminal as ٢٣٧٩٨٤ on her Arabic keyboard; every save said Qi Card did
--          not answer.
-- SAFE:    A row breaking the new shape could not be saved before either (Qi Card must accept the logins first, and they
--          never reached it), except with Latin-1 letters (é); none exists. Rows with Arabic or Persian digits are turned into
--          0-9 first anyway, so a later update of a row never fails on it (SAFE CONSTRAINT RULE). Cloud only, as the table.
-- MATCHES: sql/rpc/fn_payment_gateway_settings_ok.sql, sql/tables/business_payment_gateway.sql (its RULES line);
--          sql/RULES.md ONLINE PAYMENT GATEWAY RULE

UPDATE public.business_payment_gateway
   SET settings = pg_catalog.jsonb_build_object(
         'terminal_id', pg_catalog.translate(settings ->> 'terminal_id', '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
         'username', pg_catalog.translate(settings ->> 'username', '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'))
 WHERE provider = 'qicard' AND (settings ->> 'terminal_id' ~ '[٠-٩۰-۹]' OR settings ->> 'username' ~ '[٠-٩۰-۹]');

-- rpc/fn_payment_gateway_settings_ok.sql
CREATE OR REPLACE FUNCTION public.fn_payment_gateway_settings_ok(p_provider text, p_settings jsonb)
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

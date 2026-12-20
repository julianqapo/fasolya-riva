-- fn_admin_text_ok(p_kind text, p_value text) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   The one check of what an admin types, so every admin function and its table agree: an email (lower case once
--            trimmed, a real address shape, at most 254 characters, as admin_user and admin_alert_email hold) or a reason (3
--            to 500 characters once trimmed, as admin_action holds).
-- INPUTS:    p_kind  'email' | 'reason'; p_value  what was typed
-- OUTPUT:    true when it may be saved (after lower(btrim()) for an email, btrim() for a reason)
-- TABLES:    none
-- LOCKS:     none
-- CHECKS:    none (a pure check)
-- CALLED BY: admin_add_admin, admin_disable_admin, admin_add_alert_email, admin_remove_alert_email
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_admin_text_ok(p_kind text, p_value text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(CASE p_kind
    WHEN 'email' THEN pg_catalog.char_length(pg_catalog.btrim(p_value)) <= 254
      AND pg_catalog.lower(pg_catalog.btrim(p_value)) ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
    WHEN 'reason' THEN pg_catalog.char_length(pg_catalog.btrim(p_value)) BETWEEN 3 AND 500
    ELSE false END, false)
$$;
ALTER FUNCTION public.fn_admin_text_ok(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_text_ok(text, text) FROM PUBLIC;

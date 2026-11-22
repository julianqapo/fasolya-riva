-- update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer changes their own name, nickname, theme and light / dark mode.
-- INPUTS:    name, nickname, theme, mode
-- OUTPUT:    {"id": the customer}
-- TABLES:    customer (update)
-- LOCKS:     the customer's own row (one UPDATE)
-- CHECKS:    a customer login with an account (NOT_FOUND); nickname at most 30 characters, a mode (INVALID_VALUE)
-- CALLED BY: customer settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 OR p_color_mode IS NULL OR pg_catalog.char_length(COALESCE(p_theme_id, '')) > 60 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the nickname, theme and mode', NULL, NULL);
  END IF;
  UPDATE public.customer SET name = p_name, nickname = NULLIF(pg_catalog.btrim(p_nickname), ''), theme_id = p_theme_id, color_mode = p_color_mode
   WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.update_my_profile(text, text, text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) TO authenticated;

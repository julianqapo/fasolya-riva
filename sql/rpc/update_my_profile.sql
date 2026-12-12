-- update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer changes their own name, nickname and look (light, dark or system).
-- INPUTS:    name, nickname, mode; p_theme_id is kept only so an app of the
--            version before still works (CLAUDE.md, Going back); it is not saved (0197)
-- OUTPUT:    {"id": the customer}
-- TABLES:    customer (update)
-- LOCKS:     the customer's own row (one UPDATE)
-- CHECKS:    a customer login with an account (NOT_FOUND); a name and a nickname that are not blank (NAME_REQUIRED,
--            NICKNAME_REQUIRED, 0291: neither can be taken away again), at most 200 and 30 characters, a mode (INVALID_VALUE)
-- CALLED BY: customer settings
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, NAME_REQUIRED, NICKNAME_REQUIRED, INVALID_VALUE

CREATE FUNCTION public.update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  IF NOT COALESCE(p_name ~ '[^[:space:]]', false) THEN PERFORM public.fn_raise('NAME_REQUIRED', 'write your name', 'customer', NULL); END IF;
  IF NOT COALESCE(p_nickname ~ '[^[:space:]]', false) THEN PERFORM public.fn_raise('NICKNAME_REQUIRED', 'write a nickname', 'customer', NULL); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(p_name)) > 200 OR pg_catalog.char_length(pg_catalog.btrim(p_nickname)) > 30 OR p_color_mode IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, nickname and mode', NULL, NULL);
  END IF;
  UPDATE public.customer SET name = pg_catalog.btrim(p_name), nickname = pg_catalog.btrim(p_nickname), color_mode = p_color_mode
   WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.update_my_profile(text, text, text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_my_profile(text, text, text, public.color_mode) TO authenticated;

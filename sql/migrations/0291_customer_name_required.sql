-- 0291_customer_name_required
--
-- RUNS ON: cloud
-- WHAT:    Every customer account has a name and a nickname, with email or with Face ID (PASSKEY SIGN-UP RULE point 3):
--          - register_customer refuses a blank name (NAME_REQUIRED) or a blank nickname (NICKNAME_REQUIRED), saves both
--            trimmed, and fills them in on an account kept from before with none, its other choices untouched;
--          - update_my_profile refuses taking either away (NAME_REQUIRED, NICKNAME_REQUIRED);
--          - customer: CHECK a live account has both, neither blank (customer_complete_check, NOT VALID).
-- WHY:     Owner, 2026-12-12: Face ID asked nothing, so accounts had no name for a debt and no nickname for gift wishes
--          and chat; the name and nickname are now asked once at sign-up and the login page asks again until they are
--          given, so nobody skips it by closing the page. The name stays private (staff see it only for a debt the
--          customer confirmed); the nickname is what other customers see.
--          Example: Sara taps "Use Face ID or fingerprint", looks at her phone, writes "Sara Haddad" and "Sara", and is in.
-- SAFE:    Same inputs and outputs. The CHECK is NOT VALID (SAFE CONSTRAINT RULE): accounts already made with Face ID and
--          no name are not repaired here (nobody but the customer knows their name); the app sends them to the name step
--          before any other page, and register_customer completes them. The customer table is cloud only, so no shop PC
--          writes it (no second update needed).
-- MATCHES: sql/rpc/register_customer.sql, sql/rpc/update_my_profile.sql, sql/tables/customer.sql; sql/RULES.md PASSKEY
--          SIGN-UP RULE, EMAIL CODE LOGIN RULE
-- TESTS:   sql_test/attack/89_customer_name_required.sql

-- tables/customer.sql (SAFE CONSTRAINT RULE: NOT VALID)
ALTER TABLE public.customer ADD CONSTRAINT customer_complete_check CHECK (is_deleted
    OR (COALESCE(name ~ '[^[:space:]]', false) AND COALESCE(nickname ~ '[^[:space:]]', false))) NOT VALID;

-- rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_name text := pg_catalog.btrim(p_name); v_nick text := pg_catalog.btrim(p_nickname);
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  -- any character that is not blank (as fn_name_filled): a name of only spaces or a tab is no name
  IF NOT COALESCE(p_name ~ '[^[:space:]]', false) THEN PERFORM public.fn_raise('NAME_REQUIRED', 'write your name', 'customer', NULL); END IF;
  IF NOT COALESCE(p_nickname ~ '[^[:space:]]', false) THEN PERFORM public.fn_raise('NICKNAME_REQUIRED', 'write a nickname', 'customer', NULL); END IF;
  IF pg_catalog.char_length(v_name) > 200 OR pg_catalog.char_length(v_nick) > 30 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name has at most 200 characters, a nickname at most 30', NULL, NULL);
  END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, public.fn_customer_email(), v_name, v_nick)
  ON CONFLICT (id) DO UPDATE SET
     name = EXCLUDED.name, nickname = EXCLUDED.nickname,
     -- a deleted account opens again empty (0082); an account kept from before 0291 with no name or nickname keeps the rest
     email        = CASE WHEN public.customer.is_deleted THEN EXCLUDED.email ELSE public.customer.email END,
     photo_choice = CASE WHEN public.customer.is_deleted THEN 'default' ELSE public.customer.photo_choice END,
     photo_path   = CASE WHEN public.customer.is_deleted THEN NULL ELSE public.customer.photo_path END,
     enable_chat  = public.customer.is_deleted OR public.customer.enable_chat,
     color_mode   = CASE WHEN public.customer.is_deleted THEN 'system' ELSE public.customer.color_mode END,
     language     = CASE WHEN public.customer.is_deleted THEN NULL ELSE public.customer.language END,
     created_at   = CASE WHEN public.customer.is_deleted THEN pg_catalog.now() ELSE public.customer.created_at END,
     is_deleted = false, deleted_at = NULL
   WHERE public.customer.is_deleted
      OR NOT COALESCE(public.customer.name ~ '[^[:space:]]', false) OR NOT COALESCE(public.customer.nickname ~ '[^[:space:]]', false);
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

-- rpc/update_my_profile.sql
CREATE OR REPLACE FUNCTION public.update_my_profile(p_name text, p_nickname text, p_theme_id text, p_color_mode public.color_mode)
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

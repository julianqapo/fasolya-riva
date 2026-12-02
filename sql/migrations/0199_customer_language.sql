-- 0199_customer_language
--
-- RUNS ON: cloud
-- WHAT:    customer.language: the app language a customer chose ('en', 'ar', 'syr', 'ku'; NULL = never chosen), and
--          set_my_customer_language to save it. get_my_profile answers it; register_customer clears it when a deleted
--          account is opened again, as it resets the look.
-- WHY:     Owner, 2026-12-01, the same as 0198 for staff. Example: Lana reads Kurdish; she signs in on her new phone and
--          the app opens in Kurdish, not in Arabic.
-- SAFE:    A new column that may be empty; its CHECK is NOT VALID (SAFE CONSTRAINT RULE). The customer table is cloud
--          only, never synced. No column read grant: other logins never see it; the customer reads it through
--          get_my_profile. An app of the version before ignores the new key in get_my_profile.
-- MATCHES: sql/tables/customer.sql, sql/rpc/set_my_customer_language.sql, sql/rpc/get_my_profile.sql,
--          sql/rpc/register_customer.sql

-- sql/tables/customer.sql
ALTER TABLE public.customer ADD COLUMN language varchar(3) NULL;
ALTER TABLE public.customer ADD CONSTRAINT customer_language_check CHECK (language IN ('en', 'ar', 'syr', 'ku')) NOT VALID;

-- sql/rpc/set_my_customer_language.sql
CREATE FUNCTION public.set_my_customer_language(p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();

  IF p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose en, ar, syr or ku', NULL, NULL);
  END IF;
  UPDATE public.customer SET language = p_language WHERE id = v_me AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.set_my_customer_language(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_customer_language(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_customer_language(text) TO authenticated;

-- sql/rpc/get_my_profile.sql
CREATE OR REPLACE FUNCTION public.get_my_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id', c.id, 'name', c.name, 'email', c.email, 'nickname', c.nickname,
            'color_mode', c.color_mode, 'language', c.language,
            'photo_choice', c.photo_choice, 'photo_path', c.photo_path,
            'enable_chat', c.enable_chat) FROM public.customer c WHERE c.id = v_me);
END
$$;
ALTER FUNCTION public.get_my_profile() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;

-- sql/rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, auth.jwt() ->> 'email', p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, photo_choice = 'default', photo_path = NULL,
     enable_chat = true, color_mode = 'system', language = NULL, is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

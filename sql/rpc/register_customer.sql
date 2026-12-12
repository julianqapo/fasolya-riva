-- register_customer(p_name text, p_nickname text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Creates the logged-in customer's account row (Customer.id = auth.uid()) at the name step of sign-up; calling it again
--            changes nothing. An account made before 0291 with no name or no nickname gets them here, its other choices kept
--            (owner, 2026-12-12: every account has both; the login page asks until they are given).
--            A login whose customer account was deleted gets a new, empty one: the same row (bills point to its id) opened again
--            with created_at = now(), so none of the old account's orders, deliveries, joins or debts show (ONE LOGIN TWO APPS RULE
--            point 4, 0082). Example: Omar deleted his customer account in March but kept his bakery's login; in April he orders again.
--            The email saved is the login's real one; an account made with Face ID or a fingerprint has none yet (fn_customer_email,
--            0288: its stand-in address is never saved), until the customer adds one (set_my_customer_email).
-- INPUTS:    their name (private: staff see it only for a debt the customer confirmed) and their nickname (what other
--            customers see, on gift wishes and in chat), both required, with Face ID too (PASSKEY SIGN-UP RULE, 0291)
-- OUTPUT:    {"id": the customer}
-- TABLES:    customer (insert, or update of a deleted row)
-- LOCKS:     the primary key (one INSERT … ON CONFLICT … DO UPDATE … WHERE is_deleted: two taps at once open it once)
-- CHECKS:    a customer login (fn_customer_uid, NO_PERMISSION; a deleted account is let in here only); a name that is not blank
--            (NAME_REQUIRED) of at most 200 characters, a nickname that is not blank (NICKNAME_REQUIRED) of at most 30 (INVALID_VALUE);
--            both are saved trimmed. The table holds the same (customer_complete_check, 0291).
-- CALLED BY: the customer app after sign-up
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
--            The reopened account starts with chat on again (enable_chat, 0153), the look on Automatic and no language
--            chosen (0199), as every new account does.
-- ERRORS:    NO_PERMISSION, NAME_REQUIRED, NICKNAME_REQUIRED, INVALID_VALUE

CREATE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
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

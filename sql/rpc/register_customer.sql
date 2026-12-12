-- register_customer(p_name text, p_nickname text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Creates the logged-in customer's account row (Customer.id = auth.uid()) after sign-up; calling it again changes nothing.
--            A login whose customer account was deleted gets a new, empty one: the same row (bills point to its id) opened again
--            with created_at = now(), so none of the old account's orders, deliveries, joins or debts show (ONE LOGIN TWO APPS RULE
--            point 4, 0082). Example: Omar deleted his customer account in March but kept his bakery's login; in April he orders again.
--            The email saved is the login's real one; an account made with Face ID or a fingerprint has none yet (fn_customer_email,
--            0288: its stand-in address is never saved), until the customer adds one (set_my_customer_email).
-- INPUTS:    their name, none for an account made with Face ID (it asks nothing: PASSKEY SIGN-UP RULE; a debt asks it,
--            answer_debt_request); an optional nickname other customers will see
-- OUTPUT:    {"id": the customer}
-- TABLES:    customer (insert, or update of a deleted row)
-- LOCKS:     the primary key (one INSERT … ON CONFLICT … DO UPDATE … WHERE is_deleted: two taps at once open it once)
-- CHECKS:    a customer login (fn_customer_uid, NO_PERMISSION; a deleted account is let in here only); a nickname of at most 30 characters (INVALID_VALUE)
-- CALLED BY: the customer app after sign-up
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
--            The reopened account starts with chat on again (enable_chat, 0153), the look on Automatic and no language
--            chosen (0199), as every new account does.
-- ERRORS:    NO_PERMISSION, INVALID_VALUE

CREATE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, public.fn_customer_email(), p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, photo_choice = 'default', photo_path = NULL,
     enable_chat = true, color_mode = 'system', language = NULL, is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

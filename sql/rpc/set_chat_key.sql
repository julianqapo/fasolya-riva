-- set_chat_key(p_id_business bigint, p_id_customer_chat bigint, p_public_key text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   CHAT ENCRYPTION RULE (0298): the caller's phone puts its public key on a chat it is in (asked or accepted), so
--            the other phone can lock messages that only this phone can open. The phone's secret key never leaves it. Called
--            after asking, after accepting, and again when the caller opens the chat on a phone whose key is not the one
--            saved (a second device, a cleared browser): from then on new messages are for that phone; older ones stay
--            locked to the old one.
-- INPUTS:    the business; the chat; the phone's P-256 public key (65 bytes, base64: "B" then 86 characters then "=")
-- OUTPUT:    {"id": the chat}
-- TABLES:    customer_chat (update)
-- LOCKS:     the chat row, by a one-statement compare-and-set (UPDATE … WHERE the caller is in it and it is not declined)
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); the key's shape (INVALID_VALUE); the caller is in this chat, asked or
--            accepted (NOT_FOUND)
-- CALLED BY: the customer app, through the cloud API (customer-api)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CHAT_UNAVAILABLE, INVALID_VALUE, NOT_FOUND

CREATE FUNCTION public.set_chat_key(p_id_business bigint, p_id_customer_chat bigint, p_public_key text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;
  IF p_public_key IS NULL OR p_public_key !~ '^B[A-Za-z0-9+/]{86}=$' THEN PERFORM public.fn_raise('INVALID_VALUE', 'a P-256 public key', NULL, NULL); END IF;
  UPDATE public.customer_chat
     SET requester_key = CASE WHEN id_customer_requester = v_me THEN p_public_key ELSE requester_key END,
         receiver_key  = CASE WHEN id_customer_receiver  = v_me THEN p_public_key ELSE receiver_key END
   WHERE id_business = p_id_business AND id = p_id_customer_chat AND status <> 'declined'
     AND v_me IN (id_customer_requester, id_customer_receiver)
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'chat not found', 'customer_chat', p_id_customer_chat); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_chat_key(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_chat_key(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_chat_key(bigint, bigint, text) TO authenticated;

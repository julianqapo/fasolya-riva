-- send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text DEFAULT NULL, p_ciphertext text DEFAULT NULL,
--                   p_iv text DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Sends a message in an accepted chat, only while both people are still seated here. Since 0298 (CHAT ENCRYPTION
--            RULE) only a locked message: the sender's phone locks the text with a key made from its own secret key and the
--            other phone's public key (AES-GCM), and only those two phones can open it. The database keeps the locked text,
--            its 12-byte starting value (iv) and the two public keys it was locked for, which it copies from the chat itself,
--            never from the request. Plain text is refused. Neither is ever written to the error log.
-- INPUTS:    the business; the chat; p_ciphertext (base64, at most 5,600 characters: 1,000 characters of text); p_iv (12 bytes,
--            base64); p_body is kept only so an older app's call gets a clear refusal (CHAT_NOT_ENCRYPTED), never saved
-- OUTPUT:    {"id": the message}
-- TABLES:    customer_chat, join_table (read), customer_chat_message (insert)
-- LOCKS:     the chat FOR SHARE (its keys stay the ones copied while the message is saved)
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); no plain text (CHAT_NOT_ENCRYPTED); the shapes (INVALID_VALUE); the caller is in an
--            accepted chat here (NOT_FOUND); both phones' keys are on the chat (CHAT_KEY_MISSING); both still seated (NOT_SEATED)
-- CALLED BY: the customer app, through the cloud API (customer-api)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, CHAT_NOT_ENCRYPTED, INVALID_VALUE, NOT_FOUND, CHAT_KEY_MISSING, NOT_SEATED, CHAT_UNAVAILABLE

CREATE FUNCTION public.send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text DEFAULT NULL,
                                         p_ciphertext text DEFAULT NULL, p_iv text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_other uuid; v_mine text; v_theirs text;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;

  IF p_body IS NOT NULL THEN PERFORM public.fn_raise('CHAT_NOT_ENCRYPTED', 'messages are locked on the phone', NULL, NULL); END IF;
  IF p_ciphertext IS NULL OR p_ciphertext !~ '^[A-Za-z0-9+/]+={0,2}$' OR pg_catalog.char_length(p_ciphertext) NOT BETWEEN 24 AND 5600
     OR pg_catalog.char_length(p_ciphertext) % 4 <> 0 OR p_iv IS NULL OR p_iv !~ '^[A-Za-z0-9+/]{16}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a locked message', NULL, NULL);
  END IF;
  SELECT CASE WHEN id_customer_requester = v_me THEN id_customer_receiver ELSE id_customer_requester END,
         CASE WHEN id_customer_requester = v_me THEN requester_key ELSE receiver_key END,
         CASE WHEN id_customer_requester = v_me THEN receiver_key ELSE requester_key END
    INTO v_other, v_mine, v_theirs
    FROM public.customer_chat WHERE id_business = p_id_business AND id = p_id_customer_chat AND status = 'accepted'
     AND v_me IN (id_customer_requester, id_customer_receiver) FOR SHARE;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'chat not found', 'customer_chat', p_id_customer_chat); END IF;
  IF v_mine IS NULL OR v_theirs IS NULL THEN PERFORM public.fn_raise('CHAT_KEY_MISSING', 'a phone has no key on this chat yet', 'customer_chat', p_id_customer_chat); END IF;
  IF (SELECT pg_catalog.count(*) FROM public.join_table WHERE id_business = p_id_business AND id_customer IN (v_me, v_other) AND NOT is_discharged) < 2 THEN
    PERFORM public.fn_raise('NOT_SEATED', 'one of you has left', 'customer_chat', p_id_customer_chat);
  END IF;
  INSERT INTO public.customer_chat_message (id_business, id_customer_chat, id_customer_sender, ciphertext, iv, sender_key, receiver_key)
  VALUES (p_id_business, p_id_customer_chat, v_me, p_ciphertext, p_iv, v_mine, v_theirs) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.send_chat_message(bigint, bigint, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.send_chat_message(bigint, bigint, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.send_chat_message(bigint, bigint, text, text, text) TO authenticated;

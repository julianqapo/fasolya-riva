-- 0298_chat_encryption
--
-- RUNS ON: cloud
-- WHAT:    Customer chats are locked on the phones (CHAT ENCRYPTION RULE): customer_chat gets each phone's public key
--          (requester_key, receiver_key), set by the new set_chat_key; customer_chat_message gets the locked text, its iv and
--          the two keys it was locked for, and refuses plain text (body is no longer saved). send_chat_message takes the
--          locked text (p_ciphertext, p_iv); p_body stays as an input with a default, refused with CHAT_NOT_ENCRYPTED.
-- WHY:     The owner (2026-12-13): no one but the two people may read a chat, not the restaurant, not the developer. The
--          database kept the text readable to anyone with access to it.
-- SAFE:    customer_chat_message is cloud only and short-lived (deleted when either person leaves): its plain messages are
--          deleted here, then the new CHECKs are added NOT VALID (SAFE CONSTRAINT RULE). New nullable columns; body loses
--          NOT NULL (no row breaks). send_chat_message is dropped and made again with two new inputs, each with a default,
--          so an older app's call still finds it (and is refused with a clear code).
-- MATCHES: sql/tables/customer_chat.sql, sql/tables/customer_chat_message.sql, sql/rpc/set_chat_key.sql,
--          sql/rpc/send_chat_message.sql

ALTER TABLE public.customer_chat ADD COLUMN requester_key text NULL, ADD COLUMN receiver_key text NULL;
ALTER TABLE public.customer_chat ADD CONSTRAINT customer_chat_keys_check
  CHECK ((requester_key IS NULL OR requester_key ~ '^B[A-Za-z0-9+/]{86}=$') AND (receiver_key IS NULL OR receiver_key ~ '^B[A-Za-z0-9+/]{86}=$')) NOT VALID;

-- the plain messages: deleted (a chat lasts one visit; the people still seated see their chat empty and go on, locked)
DELETE FROM public.customer_chat_message;
ALTER TABLE public.customer_chat_message ALTER COLUMN body DROP NOT NULL;
ALTER TABLE public.customer_chat_message ADD COLUMN ciphertext text NULL, ADD COLUMN iv text NULL,
  ADD COLUMN sender_key text NULL, ADD COLUMN receiver_key text NULL;
ALTER TABLE public.customer_chat_message ADD CONSTRAINT customer_chat_message_locked_check
  CHECK (body IS NULL AND ciphertext ~ '^[A-Za-z0-9+/]+={0,2}$' AND pg_catalog.char_length(ciphertext) BETWEEN 24 AND 5600
    AND pg_catalog.char_length(ciphertext) % 4 = 0 AND iv ~ '^[A-Za-z0-9+/]{16}$' AND sender_key ~ '^B[A-Za-z0-9+/]{86}=$' AND receiver_key ~ '^B[A-Za-z0-9+/]{86}=$') NOT VALID;

DROP FUNCTION public.send_chat_message(bigint, bigint, text);

-- sql/rpc/set_chat_key.sql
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

-- sql/rpc/send_chat_message.sql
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

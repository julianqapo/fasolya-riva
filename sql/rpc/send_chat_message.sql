-- send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Sends a text message in an accepted chat, only while both people are still seated here. The text is never written
--            to the error log.
-- INPUTS:    the business; the chat; the text (1–1000 characters)
-- OUTPUT:    {"id": the message}
-- TABLES:    customer_chat, join_table (read), customer_chat_message (insert)
-- LOCKS:     none (the chat's existence is read; a chat deleted at the same moment makes the insert fail on its foreign key)
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); 1–1000 characters (INVALID_VALUE); the caller is in an accepted chat here (NOT_FOUND); both still seated (NOT_SEATED)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, NOT_FOUND, NOT_SEATED, CHAT_UNAVAILABLE

CREATE FUNCTION public.send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_other uuid;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;

  IF pg_catalog.char_length(COALESCE(p_body, '')) NOT BETWEEN 1 AND 1000 THEN PERFORM public.fn_raise('INVALID_VALUE', '1 to 1000 characters', NULL, NULL); END IF;
  SELECT CASE WHEN id_customer_requester = v_me THEN id_customer_receiver ELSE id_customer_requester END INTO v_other
    FROM public.customer_chat WHERE id_business = p_id_business AND id = p_id_customer_chat AND status = 'accepted'
     AND v_me IN (id_customer_requester, id_customer_receiver) FOR SHARE;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'chat not found', 'customer_chat', p_id_customer_chat); END IF;
  IF (SELECT pg_catalog.count(*) FROM public.join_table WHERE id_business = p_id_business AND id_customer IN (v_me, v_other) AND NOT is_discharged) < 2 THEN
    PERFORM public.fn_raise('NOT_SEATED', 'one of you has left', 'customer_chat', p_id_customer_chat);
  END IF;
  INSERT INTO public.customer_chat_message (id_business, id_customer_chat, id_customer_sender, body)
  VALUES (p_id_business, p_id_customer_chat, v_me, p_body) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.send_chat_message(bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.send_chat_message(bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.send_chat_message(bigint, bigint, text) TO authenticated;

-- request_chat(p_id_business bigint, p_id_join_table bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Asks a person picked by their join number for a one-to-one chat (CUSTOMER CHAT RULE). No message can be sent until
--            they accept.
-- INPUTS:    the business; the other person's join number
-- OUTPUT:    {"id": the chat}
-- TABLES:    customer (lock), join_table, customer_block, customer_chat (read, insert)
-- LOCKS:     both customer rows FOR UPDATE, smaller id first (the same as block_customer), BEFORE either seat is read
--            (0109): leave_table and join_reservation hold the leaver's row, a bill close holds this business lock, so a
--            person leaving at the same second is seen as gone (NOT_FOUND), never asked; the one-chat-per-pair UNIQUE rule
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); the asker has a nickname (NICKNAME_REQUIRED, 0151) and chat on (CHAT_OFF, 0153);
--            seated here (NOT_SEATED); the person is here, open, with a nickname (NOT_FOUND); no block either way, and their
--            chat on (CHAT_UNAVAILABLE, 0153: the same words as a block, so the asker cannot tell which);
--            no chat between them here yet, declined included (CHAT_EXISTS)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NICKNAME_REQUIRED, CHAT_OFF, NOT_SEATED, NOT_FOUND, CHAT_UNAVAILABLE, CHAT_EXISTS

CREATE FUNCTION public.request_chat(p_id_business bigint, p_id_join_table bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_other uuid; v_obill bigint;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;

  PERFORM public.fn_block_on_lockdown(p_id_business);
  -- LOCK BEFORE READ (0109): both people's rows first, smaller id first, then their seats are read. Every way a seat ends
  -- holds one of these rows or this business lock, so a person who leaves at the same second is seen as gone.
  SELECT id_customer INTO v_other FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;
  PERFORM 1 FROM public.customer WHERE id IN (v_me, v_other) ORDER BY id FOR UPDATE;
  -- the asker needs a nickname too (0151): the other person's list shows only people with one (list_my_chats), so a
  -- request from someone without one would wait unseen forever, and CHAT_EXISTS would stop them asking again
  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted AND nickname IS NOT NULL;
  IF NOT FOUND THEN PERFORM public.fn_raise('NICKNAME_REQUIRED', 'choose a nickname first', 'customer', NULL); END IF;
  -- 0153: an asker with chat off is in nobody's list, so they may not ask either (read after the lock: set_enable_chat holds it)
  PERFORM 1 FROM public.customer WHERE id = v_me AND enable_chat;
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_OFF', 'turn chat on in Account first', 'customer', NULL); END IF;
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  -- the person behind a join number (PERSON PICK RULE): open, here, on an open bill, with a nickname, no block either way
  SELECT j.id_customer, j.id_reservation INTO v_other, v_obill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
   WHERE j.id_business = p_id_business AND j.id = p_id_join_table AND NOT j.is_discharged AND j.id_customer <> v_me;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this person is not here', 'join_table', p_id_join_table); END IF;
  -- a block either way, or chat turned off (0153): the same answer, so the asker never learns which
  IF EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = v_other)
                                                  OR (b.id_customer_blocker = v_other AND b.id_customer_blocked = v_me))
     OR NOT EXISTS (SELECT 1 FROM public.customer WHERE id = v_other AND enable_chat) THEN
    PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'this person isn''t available for chat', 'join_table', p_id_join_table);
  END IF;
  IF EXISTS (SELECT 1 FROM public.customer_chat WHERE id_business = p_id_business
               AND LEAST(id_customer_requester, id_customer_receiver) = LEAST(v_me, v_other)
               AND GREATEST(id_customer_requester, id_customer_receiver) = GREATEST(v_me, v_other)) THEN
    PERFORM public.fn_raise('CHAT_EXISTS', 'you already asked this person this visit', 'customer_chat', NULL);
  END IF;
  INSERT INTO public.customer_chat (id_business, id_customer_requester, id_customer_receiver, id_reservation_requester, id_reservation_receiver)
  VALUES (p_id_business, v_me, v_other, v_bill, v_obill) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.request_chat(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_chat(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_chat(bigint, bigint) TO authenticated;

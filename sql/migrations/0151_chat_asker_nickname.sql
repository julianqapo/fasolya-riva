-- 0151_chat_asker_nickname
--
-- RUNS ON: cloud
-- WHAT:    request_chat refuses an asker with no nickname (NICKNAME_REQUIRED), as create_gift_wish already does.
-- WHY:     The other person's Chat list (list_my_chats) and people list show only people with a nickname, so a request
--          from someone without one was saved but never seen; it waited "Request sent" forever, and CHAT_EXISTS stopped
--          the asker from asking again. Example: Sara has no nickname and asks Lana; Sara waits, Lana's bell stays empty.
-- SAFE:    Only refuses a request that could never be answered; requests already saved are kept, and show as soon as
--          their asker sets a nickname.
-- MATCHES: sql/rpc/request_chat.sql

-- sql/rpc/request_chat.sql
CREATE OR REPLACE FUNCTION public.request_chat(p_id_business bigint, p_id_join_table bigint)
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
  IF EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = v_other)
                                                  OR (b.id_customer_blocker = v_other AND b.id_customer_blocked = v_me)) THEN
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

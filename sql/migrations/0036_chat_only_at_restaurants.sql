-- 0036_chat_only_at_restaurants
--
-- RUNS ON: cloud
-- WHAT:    list_people_here, request_chat, answer_chat, send_chat_message and block_customer refuse a business that is not
--          a restaurant (CHAT_UNAVAILABLE), like create_gift_wish already did.
-- WHY:     CUSTOMER CHAT RULE: a customer can chat only while their bill is at a restaurant. The rule was written but not
--          checked. Example: a patient who scanned a clinic room's code saw the nicknames and room numbers of the other
--          patients and could ask them to chat. Found by sql_test/attack/09_privacy.sql (N04), 2026-11-22.
-- MATCHES: sql/rpc/list_people_here.sql, request_chat.sql, answer_chat.sql, send_chat_message.sql, block_customer.sql

CREATE OR REPLACE FUNCTION public.list_people_here(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;
  SELECT j.id, j.id_reservation INTO v_join, v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
    IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join_table', j.id, 'nickname', c.nickname, 'table_number', pl.number)
           ORDER BY pl.number, j.id)
    FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE j.id_business = p_id_business AND NOT j.is_discharged AND j.id_customer <> v_me
     AND NOT EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = j.id_customer)
                                                         OR (b.id_customer_blocker = j.id_customer AND b.id_customer_blocked = v_me))), '[]'::jsonb);
END
$$;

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
  PERFORM 1 FROM public.customer WHERE id IN (v_me, v_other) ORDER BY id FOR UPDATE;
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

CREATE OR REPLACE FUNCTION public.answer_chat(p_id_business bigint, p_id_customer_chat bigint, p_accept boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();
  -- CUSTOMER CHAT RULE: chat, blocks and the people list exist only at restaurants (a clinic patient must not see the others)
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;

  UPDATE public.customer_chat SET status = CASE WHEN COALESCE(p_accept, false) THEN 'accepted'::public.chat_status ELSE 'declined'::public.chat_status END,
         answered_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_customer_chat AND id_customer_receiver = v_me AND status = 'requested'
   RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'no request to answer', 'customer_chat', p_id_customer_chat); END IF;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;

CREATE OR REPLACE FUNCTION public.send_chat_message(p_id_business bigint, p_id_customer_chat bigint, p_body text)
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

CREATE OR REPLACE FUNCTION public.block_customer(p_id_business bigint, p_id_join_table bigint, p_id_customer_chat bigint)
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

  IF (p_id_join_table IS NULL) = (p_id_customer_chat IS NULL) THEN PERFORM public.fn_raise('INVALID_VALUE', 'pick one person', NULL, NULL); END IF;
  IF p_id_join_table IS NOT NULL THEN

  -- the person behind a join number (PERSON PICK RULE): open, here, on an open bill, with a nickname, no block either way
  SELECT j.id_customer, j.id_reservation INTO v_other, v_obill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer
   WHERE j.id_business = p_id_business AND j.id = p_id_join_table AND NOT j.is_discharged AND j.id_customer <> v_me;
  ELSE
    SELECT CASE WHEN id_customer_requester = v_me THEN id_customer_receiver ELSE id_customer_requester END INTO v_other
      FROM public.customer_chat WHERE id_business = p_id_business AND id = p_id_customer_chat AND v_me IN (id_customer_requester, id_customer_receiver);
  END IF;
  IF v_other IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'this person is not here', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id IN (v_me, v_other) ORDER BY id FOR UPDATE;
  INSERT INTO public.customer_block (id_customer_blocker, id_customer_blocked) VALUES (v_me, v_other)
  ON CONFLICT (id_customer_blocker, id_customer_blocked) DO UPDATE SET created_at = public.customer_block.created_at RETURNING id INTO v_id;
  DELETE FROM public.customer_chat_message m USING public.customer_chat c
   WHERE c.id_business = m.id_business AND c.id = m.id_customer_chat
     AND LEAST(c.id_customer_requester, c.id_customer_receiver) = LEAST(v_me, v_other)
     AND GREATEST(c.id_customer_requester, c.id_customer_receiver) = GREATEST(v_me, v_other);
  DELETE FROM public.customer_chat WHERE LEAST(id_customer_requester, id_customer_receiver) = LEAST(v_me, v_other)
     AND GREATEST(id_customer_requester, id_customer_receiver) = GREATEST(v_me, v_other);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;

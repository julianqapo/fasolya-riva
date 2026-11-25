-- 0109_chat_sees_who_left
--
-- RUNS ON: cloud
-- WHAT:    CUSTOMER CHAT RULE, LOCK BEFORE READ RULE: request_chat locks both people's customer rows BEFORE it reads their
--          seats (it read them first and locked after), and leave_table locks the leaver's own customer row before it ends
--          the join. Every way a seat ends now holds the person's row (leave_table, join_reservation, delete_customer_account)
--          or the business lock (a bill close), so a chat asked at the same second waits and then sees the person gone.
-- WHY:     Review 2026-11-25, finding 2 (owner's OK). Example: Sara taps "Chat" on Omar while Omar taps "Leave table" at the
--          same second; Sara's request saw Omar still seated, Omar's leave deleted his chats (none yet), and then Sara's chat
--          was saved: a chat with someone who had gone, never deleted until Sara left.
-- MATCHES: sql/rpc/request_chat.sql, sql/rpc/leave_table.sql; sql/RULES.md CUSTOMER CHAT RULE, LOCK BEFORE READ RULE

-- rpc/request_chat.sql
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

-- rpc/leave_table.sql
CREATE OR REPLACE FUNCTION public.leave_table(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  -- LOCK BEFORE READ (0109): the leaver's own row, the one request_chat locks before it reads a seat, so a chat asked at
  -- the same second waits and then sees the person gone
  PERFORM 1 FROM public.customer WHERE id = v_me FOR UPDATE;
  SELECT id INTO v_id FROM public.join_table WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged;
  IF v_id IS NULL THEN RETURN pg_catalog.jsonb_build_object('left', false); END IF;
  PERFORM public.fn_discharge_join_row(p_id_business, v_id);
  RETURN pg_catalog.jsonb_build_object('left', true);
END
$$;
ALTER FUNCTION public.leave_table(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.leave_table(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.leave_table(bigint) TO authenticated;

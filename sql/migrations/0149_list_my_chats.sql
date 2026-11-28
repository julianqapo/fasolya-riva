-- 0149_list_my_chats
--
-- RUNS ON: cloud
-- WHAT:    list_my_chats (new): the seated customer's chats at this restaurant, with the other person as the people list
--          shows them (nickname, table, join number), each chat's state and who asked.
-- WHY:     The customer app's Chat tab and bell (built exactly as designed): each person shows "Wants to chat", "Request
--          sent", "Chatting" or "Not available", and a chat request waits in the bell. The people list alone cannot say
--          which chat is whose: it hides customer ids (PERSON PICK RULE), and a chat row has only ids.
--          Example: Sara at table 4 asks Lana to chat; Lana's bell shows "Sara wants to chat" with Decline and Accept.
-- SAFE:    One new read function; nothing a customer could not already see (the people list's nickname and table).
-- MATCHES: sql/rpc/list_my_chats.sql

-- sql/rpc/list_my_chats.sql
CREATE FUNCTION public.list_my_chats(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint;
BEGIN
  v_me := public.fn_customer_login();
  PERFORM 1 FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = p_id_business AND t.name = 'restaurant';
  IF NOT FOUND THEN PERFORM public.fn_raise('CHAT_UNAVAILABLE', 'chat is only at restaurants', 'business', p_id_business); END IF;
  SELECT j.id_reservation INTO v_bill FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'scan your table''s code first', NULL, NULL); END IF;
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', ch.id, 'status', ch.status,
           'asked_by_me', ch.id_customer_requester = v_me, 'id_join_table', j.id, 'nickname', c.nickname, 'table_number', pl.number,
           'created_at', ch.created_at) ORDER BY ch.id DESC)
    FROM public.customer_chat ch
    -- the other person, only while they still sit here (a chat ends when either leaves) and still have a nickname
    JOIN public.join_table j ON j.id_business = ch.id_business AND NOT j.is_discharged
     AND j.id_customer = CASE WHEN ch.id_customer_requester = v_me THEN ch.id_customer_receiver ELSE ch.id_customer_requester END
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
    JOIN public.customer c ON c.id = j.id_customer AND NOT c.is_deleted AND c.nickname IS NOT NULL
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE ch.id_business = p_id_business AND v_me IN (ch.id_customer_requester, ch.id_customer_receiver)), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_chats(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_chats(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_chats(bigint) TO authenticated;

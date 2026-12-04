-- list_my_chats(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The seated customer's chats at this restaurant, with the other person as the people list shows them
--            (CUSTOMER CHAT RULE): their nickname, table ("A5", 0216) and join number, whether the chat waits for an answer, was
--            accepted or declined, and who asked. The customer app's Chat tab shows each person's state from it ("Wants to
--            chat", "Request sent", "Chatting", "Not available") and opens the chat; the bell shows the requests waiting.
--            Never the other customer's id, name or email (PERSON PICK RULE): only what the people list already shows.
-- INPUTS:    the business
-- OUTPUT:    [{id, status, asked_by_me, id_join_table, nickname, table_number, created_at}]  (newest first)
-- TABLES:    customer_chat, join_table, reservation, customer, place, business, business_type (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (fn_customer_login); a restaurant (CHAT_UNAVAILABLE); seated here (NOT_SEATED)
-- CALLED BY: customer app, the table page's Chat tab and the bell
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, CHAT_UNAVAILABLE, NOT_SEATED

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
           'asked_by_me', ch.id_customer_requester = v_me, 'id_join_table', j.id, 'nickname', c.nickname, 'table_number', COALESCE(pl.characters, '') || pl.number,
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

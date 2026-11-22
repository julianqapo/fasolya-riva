-- block_customer(p_id_business bigint, p_id_join_table bigint, p_id_customer_chat bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Blocks someone picked from the list (join number) or from an open chat: any chat between the two is deleted at once,
--            and neither can ask the other again anywhere until the blocker unblocks. The blocked person is not told.
-- INPUTS:    the business; the person's join number, or a chat they are in
-- OUTPUT:    {"id": the block}
-- TABLES:    customer (lock), customer_block (insert), customer_chat, customer_chat_message (delete)
-- LOCKS:     both customer rows FOR UPDATE, smaller id first (the same as request_chat); the UNIQUE pair rule
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); exactly one handle (INVALID_VALUE); the person is found (NOT_FOUND)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, INVALID_VALUE, NOT_FOUND, CHAT_UNAVAILABLE

CREATE FUNCTION public.block_customer(p_id_business bigint, p_id_join_table bigint, p_id_customer_chat bigint)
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
ALTER FUNCTION public.block_customer(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.block_customer(bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.block_customer(bigint, bigint, bigint) TO authenticated;

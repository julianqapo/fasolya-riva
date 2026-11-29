-- 0153_customer_chat_switch
--
-- RUNS ON: cloud
-- WHAT:    Customers can turn chat off (owner, 2026-11-28): customer.enable_chat (on by default) and set_enable_chat.
--          - list_people_here leaves out everyone whose chat is off;
--          - request_chat refuses an asker whose chat is off (CHAT_OFF) and a person whose chat is off (CHAT_UNAVAILABLE,
--            the same words as a block, so the asker cannot tell which);
--          - set_enable_chat(false) also declines every request still waiting for that customer's answer;
--          - get_my_profile gives the switch to the Account page; register_customer turns it on for a reopened account.
-- WHY:     A customer who wants a quiet evening must not be bothered, and must not have to drop their nickname for it
--          (gift wishes need one). Example: Lana turns chat off; at table 4 nobody sees her in "People here" and nobody
--          can ask her; she still makes a gift wish under her nickname.
-- SAFE:    One new column with a default, so every existing account stays open to chat as before; its NOT NULL is a
--          CHECK ... NOT VALID (SAFE CONSTRAINT RULE) though no old row breaks it. The customer table is cloud only.
-- MATCHES: sql/tables/customer.sql, sql/rpc/set_enable_chat.sql, sql/rpc/list_people_here.sql, sql/rpc/request_chat.sql,
--          sql/rpc/get_my_profile.sql, sql/rpc/register_customer.sql; sql/RULES.md CUSTOMER CHAT RULE point 0

-- sql/tables/customer.sql
ALTER TABLE public.customer ADD COLUMN enable_chat boolean DEFAULT true;
ALTER TABLE public.customer ADD CONSTRAINT customer_enable_chat_not_null CHECK (enable_chat IS NOT NULL) NOT VALID;

-- sql/rpc/set_enable_chat.sql
CREATE FUNCTION public.set_enable_chat(p_on boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_declined integer := 0;
BEGIN
  v_me := public.fn_customer_login();
  IF p_on IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'on or off', NULL, NULL); END IF;
  PERFORM 1 FROM public.customer WHERE id = v_me FOR UPDATE;
  UPDATE public.customer SET enable_chat = p_on WHERE id = v_me;
  IF NOT p_on THEN
    UPDATE public.customer_chat SET status = 'declined', answered_at = pg_catalog.now()
     WHERE id_customer_receiver = v_me AND status = 'requested';
    GET DIAGNOSTICS v_declined = ROW_COUNT;
  END IF;
  RETURN pg_catalog.jsonb_build_object('enable_chat', p_on, 'declined', v_declined);
END
$$;
ALTER FUNCTION public.set_enable_chat(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_enable_chat(boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_enable_chat(boolean) TO authenticated;

-- sql/rpc/list_people_here.sql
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
                           AND c.enable_chat   -- 0153: chat turned off = not listed
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
   WHERE j.id_business = p_id_business AND NOT j.is_discharged AND j.id_customer <> v_me
     AND NOT EXISTS (SELECT 1 FROM public.customer_block b WHERE (b.id_customer_blocker = v_me AND b.id_customer_blocked = j.id_customer)
                                                         OR (b.id_customer_blocker = j.id_customer AND b.id_customer_blocked = v_me))), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_people_here(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_people_here(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_people_here(bigint) TO authenticated;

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

-- sql/rpc/get_my_profile.sql
CREATE OR REPLACE FUNCTION public.get_my_profile()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid;
BEGIN
  v_me := public.fn_customer_login();
  RETURN (SELECT pg_catalog.jsonb_build_object('id', c.id, 'name', c.name, 'email', c.email, 'nickname', c.nickname,
            'theme_id', c.theme_id, 'color_mode', c.color_mode,
            'photo_choice', c.photo_choice, 'photo_path', c.photo_path,
            'enable_chat', c.enable_chat) FROM public.customer c WHERE c.id = v_me);
END
$$;
ALTER FUNCTION public.get_my_profile() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_profile() TO authenticated;

-- sql/rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, auth.jwt() ->> 'email', p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, theme_id = NULL, photo_choice = 'default', photo_path = NULL,
     enable_chat = true, color_mode = 'system', is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

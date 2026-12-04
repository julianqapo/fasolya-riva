-- list_people_here(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   For chat (CUSTOMER CHAT RULE): the other seated customers here who have a nickname: nickname, table ("A5": its letters and number, 0216) and join
--            number only, never an id, name, phone or email; nobody blocked either way; nobody who turned chat off
--            (customer.enable_chat, 0153). The caller sees the list even with their own chat off (the page says it is off).
-- INPUTS:    the business
-- OUTPUT:    [{id_join_table, nickname, table_number}]
-- TABLES:    join_table, customer, customer_block, reservation, place (read)
-- LOCKS:     none (a read)
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); seated here (NOT_SEATED)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_SEATED, CHAT_UNAVAILABLE

CREATE FUNCTION public.list_people_here(p_id_business bigint)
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
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join_table', j.id, 'nickname', c.nickname, 'table_number', COALESCE(pl.characters, '') || pl.number)
           ORDER BY pl.number, pl.characters, j.id)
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

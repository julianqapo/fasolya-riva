-- answer_chat(p_id_business bigint, p_id_customer_chat bigint, p_accept boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The person asked accepts or declines a chat. A declined chat stays until the visit ends, which blocks asking again.
-- INPUTS:    the business; the chat; accept or decline
-- OUTPUT:    {"id": the chat}
-- TABLES:    customer_chat (update)
-- LOCKS:     the chat by compare-and-set (… AND status = 'requested')
-- CHECKS:    a restaurant (CHAT_UNAVAILABLE); the caller is the receiver of a waiting request (NOT_FOUND)
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION, NOT_FOUND, CHAT_UNAVAILABLE

CREATE FUNCTION public.answer_chat(p_id_business bigint, p_id_customer_chat bigint, p_accept boolean)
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
ALTER FUNCTION public.answer_chat(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_chat(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_chat(bigint, bigint, boolean) TO authenticated;

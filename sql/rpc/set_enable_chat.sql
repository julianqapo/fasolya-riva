-- set_enable_chat(p_on boolean) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer turns chat on or off for themself (CUSTOMER CHAT RULE point 0, 0153). Off: they are left out of
--            every people list, nobody can ask them, they cannot ask anyone, and every request still waiting for their
--            answer is declined now, as if they had tapped Decline. Chats already accepted stay (they can still block).
--            On: they are listed again. Why the waiting requests too: "off" means nobody bothers them, and a request that
--            came a second before would otherwise still wait in their bell.
-- INPUTS:    on or off
-- OUTPUT:    {"enable_chat": the new value, "declined": how many waiting requests were declined}
-- TABLES:    customer (lock, update), customer_chat (update: waiting requests to them → 'declined')
-- LOCKS:     the customer's own row FOR UPDATE first, the same row request_chat locks (both people, smaller id first),
--            so a request and the switch at the same second never pass each other: either the request is saved first
--            and declined here, or it reads "off" and is refused
-- CHECKS:    a customer login with an account (fn_customer_login); on or off, never empty (INVALID_VALUE)
-- CALLED BY: the customer app, Account → Chats and the table page's Chat tab (through the cloud API)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE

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

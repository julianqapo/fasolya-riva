-- answer_debt_request(p_id_business bigint, p_id_debt_request bigint, p_confirm boolean, p_id_customer_contact bigint DEFAULT NULL)
--   RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   DEBT CONFIRMED FIRST RULE (0235): the customer confirms or denies a debt a place asks. Confirming shares one of
--            their own saved phones with that place (they choose which), and their name: staff see them only now, so they
--            can call about the debt; before, the place knew only their nickname. An account with no name yet (made with Face
--            ID, which asks nothing: PASSKEY SIGN-UP RULE) adds it on Account first (NAME_REQUIRED, 0289). Why: staff call
--            about the debt by name; "App customer" on their books names nobody. A denial shares nothing, and the bill
--            cannot close on that debt. Answering again the same way answers the same (a retry is not an error).
-- INPUTS:    the place and its request; confirm or deny; to confirm, which of their phones to share
-- OUTPUT:    {"id", "status": "confirmed" | "denied"}
-- TABLES:    debt_request (read, update), join_table, customer, customer_contact (read)
-- LOCKS:     the request FOR UPDATE (compare-and-set from 'pending')
-- CHECKS:    a customer login; their own request, made since their account started (NOT_FOUND); a choice (INVALID_VALUE); a
--            phone only to confirm (INVALID_VALUE); to confirm, a name on their account (NAME_REQUIRED) and a phone
--            (PHONE_REQUIRED) that is their own (NOT_FOUND); still
--            waiting (DEBT_ALREADY_ANSWERED when answered the other way; DEBT_REQUEST_ENDED when the place took it back or
--            the bill closed)
-- CALLED BY: the customer app's bell, through the customer API (WHO LOGS A FAILED ACTION)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE, NOT_FOUND, NAME_REQUIRED, PHONE_REQUIRED, DEBT_ALREADY_ANSWERED,
--            DEBT_REQUEST_ENDED

CREATE FUNCTION public.answer_debt_request(p_id_business bigint, p_id_debt_request bigint, p_confirm boolean, p_id_customer_contact bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid := public.fn_customer_login(); v_status text; v_new text; v_phone text; v_name text;
BEGIN
  IF p_confirm IS NULL OR (NOT p_confirm AND p_id_customer_contact IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'confirm with a phone, or deny', 'debt_request', p_id_debt_request);
  END IF;
  SELECT d.status INTO v_status FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request AND j.id_customer = v_me
     AND d.created_at >= public.fn_rls_customer_since()
     FOR UPDATE OF d;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'debt request not found', 'debt_request', p_id_debt_request); END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = v_new OR v_status = 'used' AND p_confirm THEN
    RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', v_new);
  ELSIF v_status IN ('confirmed', 'denied', 'used') THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_request', p_id_debt_request);
  ELSIF v_status <> 'pending' THEN
    PERFORM public.fn_raise('DEBT_REQUEST_ENDED', 'the place took this request back, or the bill closed', 'debt_request', p_id_debt_request);
  END IF;
  IF p_confirm THEN
    SELECT NULLIF(pg_catalog.btrim(name), '') INTO v_name FROM public.customer WHERE id = v_me;
    IF v_name IS NULL THEN
      PERFORM public.fn_raise('NAME_REQUIRED', 'add your name on Account, then confirm: the place sees it with your phone', 'debt_request', p_id_debt_request);
    END IF;
    IF p_id_customer_contact IS NULL THEN
      PERFORM public.fn_raise('PHONE_REQUIRED', 'choose the phone the place may call about this debt', 'debt_request', p_id_debt_request);
    END IF;
    SELECT phone_number INTO v_phone FROM public.customer_contact WHERE id = p_id_customer_contact AND id_customer = v_me;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'phone not found', 'customer_contact', p_id_customer_contact); END IF;
    UPDATE public.debt_request SET status = 'confirmed', confirmed_at = pg_catalog.now(), name = v_name, phone_number = v_phone
     WHERE id_business = p_id_business AND id = p_id_debt_request;
  ELSE
    UPDATE public.debt_request SET status = 'denied', ended_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_request;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', v_new);
END
$$;
ALTER FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) TO authenticated;

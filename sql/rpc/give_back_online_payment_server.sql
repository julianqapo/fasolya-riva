-- give_back_online_payment_server(p_request_key uuid, p_id_online_payment bigint) RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10, hybrid (0303): give_back_online_payment for a tablet on a hybrid shop PC.
--            The shop PC checks the tablet's login and its corrections permission, records the drawer's take-out and the Log
--            row on its own database (record_online_payment_given_back, so the drawer is never lowered twice), then marks the
--            payment here with its own login. Asked again with the same key (its reply was lost), it answers the first answer.
-- INPUTS:    p_request_key (the tablet's); the payment
-- OUTPUT:    {"id"}
-- TABLES:    business (read), customer_online_payment (through fn_give_back_online_payment), request_key
-- LOCKS:     the request key → the payment FOR UPDATE
-- CHECKS:    the business's active local server (NO_PERMISSION, SERVER_REPLACED); a hybrid business (SYNC_NOT_HYBRID); a payment
--            given (INVALID_VALUE); those of fn_give_back_online_payment
-- RECORD:    the payment's status. No Log row here: a hybrid business's Log on the cloud is read-only (SYNC LOCK GUARD); the
--            shop PC wrote it (record_online_payment_given_back), and sync brings it here.
-- CALLED BY: the shop PC program, for a tablet's give_back_online_payment
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted to authenticated; refuses every login that is not the active local server.
-- ERRORS:    NO_PERMISSION, SERVER_REPLACED, BUSINESS_CLOSED, SYNC_NOT_HYBRID, INVALID_VALUE, NOT_FOUND, PAYMENT_ALREADY_GIVEN_BACK,
--            PAYMENT_NOT_LATE, REQUEST_KEY_*

CREATE FUNCTION public.give_back_online_payment_server(p_request_key uuid, p_id_online_payment bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_prev jsonb;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  IF p_id_online_payment IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'which payment', 'customer_online_payment', NULL);
  END IF;
  v_prev := public.fn_request_key_begin(v_biz, p_request_key, 'give_back_online_payment_server',
    pg_catalog.jsonb_build_object('p', p_id_online_payment));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM public.fn_give_back_online_payment(v_biz, p_id_online_payment);
  RETURN public.fn_request_key_finish(v_biz, p_request_key, pg_catalog.jsonb_build_object('id', p_id_online_payment));
END
$$;
ALTER FUNCTION public.give_back_online_payment_server(uuid, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.give_back_online_payment_server(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.give_back_online_payment_server(uuid, bigint) TO authenticated;

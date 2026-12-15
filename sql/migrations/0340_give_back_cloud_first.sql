-- 0340_give_back_cloud_first
--
-- RUNS ON: cloud
-- WHAT:    give_back_online_payment_server answers the payment's amount, currency and provider with its id, and gives the same
--          answer when asked again with the same key. The shop PC now marks the payment on the cloud first and records the
--          drawer's take-out and the Log row only after this answered (shop-pc/server/src/cloud/online-payments.ts), with
--          these values, also when the first answer was lost.
-- WHY:     audit #8 (owner, 2026-12-15: "online payments are online records, local is not the source of truth"): the shop PC
--          recorded first and kept its choice when the cloud failed, so the cashier's next tap with the other way was
--          ignored. Example: she tapped "through the app" by mistake, the internet dropped, she picked "in cash" and tapped
--          again; the drawer still showed the 18,000 she had handed Sara.
-- SAFE:    same inputs; the answer only gains keys.
-- MATCHES: sql/rpc/give_back_online_payment_server.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 10
-- TESTS:   sql_test/attack/97_late_online_payments.sql (LP08), shop-pc/server/src/tests/server.int.test.ts

-- rpc/give_back_online_payment_server.sql
CREATE OR REPLACE FUNCTION public.give_back_online_payment_server(p_request_key uuid, p_id_online_payment bigint)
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
  RETURN public.fn_request_key_finish(v_biz, p_request_key, public.fn_give_back_online_payment(v_biz, p_id_online_payment));
END
$$;
ALTER FUNCTION public.give_back_online_payment_server(uuid, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.give_back_online_payment_server(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.give_back_online_payment_server(uuid, bigint) TO authenticated;

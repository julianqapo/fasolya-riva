-- 0386_admin_add_month_key_first
--
-- RUNS ON: cloud
-- WHAT:    admin_add_month looks its request key up first (fn_request_key_begin), before it refuses anything, and saves its
--          answer with it (fn_request_key_finish).
-- WHY:     REQUEST KEY RULE: a refusal must mean this key saved nothing, since the admin app opens the fields with a new key
--          after one. Before, a Try again whose first try had landed could be refused (the business closed, or locked down
--          for its move to the cloud), and the next tap with its new key added a second month.
-- SAFE:    The function only; its inputs and output are unchanged. A month saved before this keeps answering its Try again
--          through its payment_ref.
-- MATCHES: sql/rpc/admin_add_month.sql
-- TESTS:   sql_test/attack/119_admin_months.sql (R02); apps/staff/app/request-key.test.ts (every keyed function)

-- sql/rpc/admin_add_month.sql
CREATE OR REPLACE FUNCTION public.admin_add_month(p_request_key uuid, p_id_business bigint, p_id_subscription_plan bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_ref text := 'admin:' || p_request_key::text;
        s public.business_subscription%ROWTYPE; p public.subscription_plan%ROWTYPE; v_first jsonb; v_out jsonb;
BEGIN
  -- the key first, before any refusal (REQUEST KEY RULE): a Try again whose first try landed gets that first answer
  IF p_request_key IS NOT NULL AND EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    v_first := public.fn_request_key_begin(p_id_business, p_request_key, 'admin_add_month',
                 pg_catalog.jsonb_build_object('plan', p_id_subscription_plan, 'reason', p_reason));
    IF v_first IS NOT NULL THEN RETURN v_first; END IF;
  END IF;
  IF p_request_key IS NULL OR NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key, and a reason of 3 to 500 characters', 'business_subscription', NULL);
  END IF;
  IF p_id_business IS NULL OR NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such business', 'business', p_id_business);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT * INTO s FROM public.business_subscription WHERE payment_ref = v_ref;
  IF FOUND THEN   -- a month saved with this key before 0386 kept keys, or the key used for another business
    IF s.id_business <> p_id_business THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this request key was used for another business', 'business_subscription', NULL);
    END IF;
    RETURN public.fn_request_key_finish(p_id_business, p_request_key, pg_catalog.jsonb_build_object('id', s.id,
      'starts_at', s.starts_at, 'expire_at', s.expire_at,
      'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = p_id_business)));
  END IF;
  SELECT * INTO p FROM public.subscription_plan WHERE id = p_id_subscription_plan;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such plan', 'subscription_plan', p_id_subscription_plan);
  END IF;
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (p_id_business, p.id, p.fee, p.currency_code, v_ref, pg_catalog.now(), pg_catalog.now())   -- dates: set by the table
  RETURNING * INTO s;
  INSERT INTO public.admin_action (id_admin_user, id_business, action, reason, details)
  VALUES (v_me, p_id_business, 'add_month', pg_catalog.btrim(p_reason),
          pg_catalog.jsonb_build_object('id_business_subscription', s.id, 'id_subscription_plan', p.id, 'fee', p.fee, 'currency_code', p.currency_code));
  v_out := pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at,
    'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = p_id_business));
  RETURN public.fn_request_key_finish(p_id_business, p_request_key, v_out);
END
$$;
ALTER FUNCTION public.admin_add_month(uuid, bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_add_month(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_add_month(uuid, bigint, bigint, text) TO authenticated;

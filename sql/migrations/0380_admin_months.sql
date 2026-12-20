-- 0380_admin_months
--
-- RUNS ON: cloud
-- WHAT:    admin_add_month (an admin adds a paid month to a business that paid by hand, at the plan's price, once per
--          request key) and admin_reverse_month (an admin takes back the latest month an admin added). SUBSCRIPTION RULE
--          point 9.
-- WHY:     Owner, 2026-12-20: activate businesses by hand from the admin app until the payment gateway is integrated.
-- SAFE:    New functions only; they write business_subscription through its existing triggers and checks.
-- MATCHES: sql/rpc/admin_add_month.sql, sql/rpc/admin_reverse_month.sql
-- TESTS:   sql_test/attack/119_admin_months.sql

-- sql/rpc/admin_add_month.sql
CREATE FUNCTION public.admin_add_month(p_request_key uuid, p_id_business bigint, p_id_subscription_plan bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_ref text := 'admin:' || p_request_key::text;
        s public.business_subscription%ROWTYPE; p public.subscription_plan%ROWTYPE;
BEGIN
  IF p_request_key IS NULL OR NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a request key, and a reason of 3 to 500 characters', 'business_subscription', NULL);
  END IF;
  IF p_id_business IS NULL OR NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business) THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such business', 'business', p_id_business);
  END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  SELECT * INTO s FROM public.business_subscription WHERE payment_ref = v_ref;
  IF FOUND THEN   -- the same tap again: the month its first try saved
    IF s.id_business <> p_id_business THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this request key was used for another business', 'business_subscription', NULL);
    END IF;
    RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at,
      'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = p_id_business));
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
  RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at,
    'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = p_id_business));
END
$$;
ALTER FUNCTION public.admin_add_month(uuid, bigint, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_add_month(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_add_month(uuid, bigint, bigint, text) TO authenticated;

-- sql/rpc/admin_reverse_month.sql
CREATE FUNCTION public.admin_reverse_month(p_id_business_subscription bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_biz bigint; s public.business_subscription%ROWTYPE;
BEGIN
  IF NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a reason of 3 to 500 characters', 'business_subscription', p_id_business_subscription);
  END IF;
  SELECT id_business INTO v_biz FROM public.business_subscription WHERE id = p_id_business_subscription;
  IF v_biz IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such month', 'business_subscription', p_id_business_subscription);
  END IF;
  PERFORM public.fn_block_on_lockdown(v_biz);
  PERFORM 1 FROM public.business WHERE id = v_biz FOR UPDATE;
  SELECT * INTO s FROM public.business_subscription WHERE id_business = v_biz AND id = p_id_business_subscription FOR UPDATE;
  IF s.reversed_at IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', s.id, 'reversed_at', s.reversed_at, 'already', true,
      'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = v_biz));
  END IF;
  IF s.payment_ref IS NULL OR s.payment_ref NOT LIKE 'admin:%' THEN
    PERFORM public.fn_raise('MONTH_PAID_ONLINE', 'only a month an admin added is taken back here', 'business_subscription', s.id);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business_subscription WHERE id_business = v_biz AND reversed_at IS NULL AND expire_at > s.expire_at) THEN
    PERFORM public.fn_raise('ADMIN_NOT_LATEST_MONTH', 'a later month comes after this one', 'business_subscription', s.id);
  END IF;
  UPDATE public.business_subscription SET reversed_at = pg_catalog.now(), reversal_ref = 'admin:' || s.id::text
   WHERE id_business = v_biz AND id = s.id
  RETURNING * INTO s;
  INSERT INTO public.admin_action (id_admin_user, id_business, action, reason, details)
  VALUES (v_me, v_biz, 'reverse_month', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_business_subscription', s.id));
  RETURN pg_catalog.jsonb_build_object('id', s.id, 'reversed_at', s.reversed_at,
    'subscribed_until', (SELECT subscribed_until FROM public.business WHERE id = v_biz));
END
$$;
ALTER FUNCTION public.admin_reverse_month(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_reverse_month(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_reverse_month(bigint, text) TO authenticated;

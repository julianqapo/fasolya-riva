-- admin_reverse_month(p_id_business_subscription bigint, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   An admin takes back a month an admin added by mistake (the wrong business, a payment that never came;
--            SUBSCRIPTION RULE point 9). The month is marked reversed, as a lost chargeback marks one (point 8), and the
--            business's paid time moves back to the end of its latest month not reversed (trg_business_subscription_apply).
--            Only a month an admin added (payment_ref 'admin:…'): a Stripe month is taken back only by Stripe's lost
--            dispute. Only the business's latest month not reversed, so the paid time moves back by exactly that month.
--            Why the latest: an earlier month reversed would leave the months after it where they are, and the business
--            would keep the time it no longer paid for. Example: a month added to Adam instead of Riva on 3 March is the
--            latest of Adam's; reversed, his paid time is what it was before.
-- INPUTS:    p_id_business_subscription  the month
--            p_reason                    why, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id", "reversed_at", "subscribed_until"}; when already reversed, the same with "already": true, nothing saved
-- TABLES:    business_subscription (lock, update), business (lock; updated by the apply trigger), admin_action (insert
--            'reverse_month')
-- LOCKS:     the admin lock (fn_admin_login(true)), then the business lock (fn_block_on_lockdown), then the business row,
--            then the month's row (FOR UPDATE), as reverse_subscription_payment
-- CHECKS:    an admin with a code from the last 10 minutes; a reason (INVALID_VALUE); the month exists (NOT_FOUND); the
--            business is not closed (BUSINESS_CLOSED); an admin added it (MONTH_PAID_ONLINE: the free month or a Stripe
--            month); it is the latest month not reversed (ADMIN_NOT_LATEST_MONTH)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login. Its record
--            is admin_action, not the business's Log.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE, NOT_FOUND, BUSINESS_CLOSED,
--            MONTH_PAID_ONLINE, ADMIN_NOT_LATEST_MONTH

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

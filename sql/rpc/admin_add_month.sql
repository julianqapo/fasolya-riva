-- admin_add_month(p_request_key uuid, p_id_business bigint, p_id_subscription_plan bigint, p_reason text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   An admin adds one paid month to a business that paid by hand (cash, a bank transfer) until the payment gateway
--            is integrated (owner, 2026-12-20; SUBSCRIPTION RULE point 9). It is a paid month like Stripe's: the same table,
--            the plan's price, dates set by the table (it starts where the paid time ends, or now), business.subscribed_until
--            moved by its trigger, so the cloud takes the business's new orders and sync again the moment this returns.
--            Its payment id is 'admin:' and the request key, and the key is looked up first, before anything is refused
--            (fn_request_key_begin, 0386), so a "Try again" after a lost answer returns the month the first try saved even
--            if the business was closed or locked down meanwhile, and two real payments are two taps with two keys (REQUEST
--            KEY RULE). Why first: the admin app opens the fields with a new key after a refusal (RequestKeys.failed); a
--            refusal of a Try again whose first try landed would let the admin add the same month again.
--            Example (fixed by 0386): the month lands, its answer is lost, Riva's shop PC starts its move to the cloud
--            (SYNC_LOCKDOWN); Try again was refused, the window opened with a new key, and the next tap added a second month.
--            Example: Riva pays 15 USD in cash at the office; the admin adds a month with "cash, receipt 41"; her paid time
--            ends a month later than it did.
-- INPUTS:    p_request_key           the tap's key (REQUEST KEY RULE)
--            p_id_business           the business that paid
--            p_id_subscription_plan  the plan it paid for (its price is copied; there is no amount to type)
--            p_reason                what was paid and how, kept on admin_action (3 to 500 characters)
-- OUTPUT:    {"id", "starts_at", "expire_at", "subscribed_until"}; the same key again returns the first answer; the
--            same key with another plan or reason is REQUEST_KEY_REUSED
-- TABLES:    request_key (insert, read, through fn_request_key_begin / _finish), business_subscription (insert, read), business (read; subscribed_until moved by its trigger), subscription_plan
--            (read), admin_action (insert 'add_month')
-- LOCKS:     the admin lock (fn_admin_login(true)), then the UNIQUE request key (a second try at once waits for the
--            first), then the business lock (fn_block_on_lockdown), then the business row
--            (trg_business_subscription_period); the UNIQUE payment_ref for the same key twice at once
-- CHECKS:    an admin with a code from the last 10 minutes; a key and a reason (INVALID_VALUE); the business exists
--            (NOT_FOUND) and is not closed (BUSINESS_CLOSED); the key not used for another business (INVALID_VALUE); the plan
--            exists (NOT_FOUND)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''. The admin from the login. Its record
--            is admin_action, not the business's Log (it is Fasolya's act, not the business's).
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED, INVALID_VALUE, NOT_FOUND, BUSINESS_CLOSED, SYNC_LOCKDOWN,
--            REQUEST_KEY_REUSED

CREATE FUNCTION public.admin_add_month(p_request_key uuid, p_id_business bigint, p_id_subscription_plan bigint, p_reason text)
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

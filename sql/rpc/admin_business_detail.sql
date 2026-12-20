-- admin_business_detail(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The admin app's window for one business (owner, 2026-12-20): what it is and how it pays, every month it had
--            (free, paid online, added by an admin, reversed), the plans a month can be added on, and what admins did to it.
--            The status and activity are fn_admin_businesses' (ADMIN LOGIN RULE point 6), so the window says what the list
--            says. can_reverse is exactly when admin_reverse_month accepts the month: added by an admin, not reversed, the
--            business's latest month not reversed, the business not closed. Why: a Reverse button the database then refuses
--            teaches the admin nothing.
--            Example: Riva paid cash twice; her latest month shows Reverse, the one before does not.
-- INPUTS:    p_id_business  the business
-- OUTPUT:    {"business": {id, name, organization_slug, email, business_type, sync_type, created_at, closed_at,
--            subscribed_until, status, is_active, last_activity_at},
--            "months": [{id, plan_name, price (in cents of currency: MONEY IS A NUMBER RULE, as the plan keeps it), currency,
--            starts_at, expire_at, source 'free' | 'online' | 'admin', reversed_at, can_reverse}] newest first,
--            "plans": [{id, name, price (cents), currency}] every plan (admin_add_month takes any),
--            "actions": [{id, created_at, admin_email, action, reason, details}] the last 50 about this business}
-- TABLES:    business, business_type, business_sync, log (through fn_admin_businesses), business_subscription,
--            subscription_plan, admin_action, admin_user (read)
-- LOCKS:     none (reads only)
-- CHECKS:    an admin (fn_admin_login(false)); the business exists (NOT_FOUND)
-- CALLED BY: the admin app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, NOT_FOUND

CREATE FUNCTION public.admin_business_detail(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_business jsonb;
BEGIN
  PERFORM public.fn_admin_login(false);
  SELECT pg_catalog.to_jsonb(b) - 'server_version' - 'server_version_at' - 'last_synced_at' INTO v_business
    FROM public.fn_admin_businesses() b WHERE b.id = p_id_business;
  IF v_business IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such business', 'business', p_id_business);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'business', v_business,
    'months', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', s.id, 'plan_name', p.name, 'price', s.fee,
                 'currency', s.currency_code, 'starts_at', s.starts_at, 'expire_at', s.expire_at,
                 'source', CASE WHEN s.payment_ref IS NULL THEN 'free' WHEN s.payment_ref LIKE 'admin:%' THEN 'admin' ELSE 'online' END,
                 'reversed_at', s.reversed_at,
                 -- admin_reverse_month's own checks, in the same words
                 'can_reverse', COALESCE(s.payment_ref LIKE 'admin:%', false) AND s.reversed_at IS NULL AND v_business ->> 'closed_at' IS NULL
                   AND NOT EXISTS (SELECT 1 FROM public.business_subscription l WHERE l.id_business = s.id_business
                                     AND l.reversed_at IS NULL AND l.expire_at > s.expire_at))
                 ORDER BY s.starts_at DESC, s.id DESC)
               FROM public.business_subscription s JOIN public.subscription_plan p ON p.id = s.id_subscription_plan
              WHERE s.id_business = p_id_business), '[]'::jsonb),
    'plans', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'name', p.name, 'price', p.fee,
                 'currency', p.currency_code) ORDER BY p.is_default DESC, p.fee, p.id) FROM public.subscription_plan p), '[]'::jsonb),
    'actions', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'created_at', a.created_at,
                 'admin_email', a.admin_email, 'action', a.action, 'reason', a.reason, 'details', a.details) ORDER BY a.created_at DESC, a.id DESC)
               FROM (SELECT x.*, u.email AS admin_email FROM public.admin_action x JOIN public.admin_user u ON u.id = x.id_admin_user
                      WHERE x.id_business = p_id_business ORDER BY x.created_at DESC, x.id DESC LIMIT 50) a), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.admin_business_detail(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_business_detail(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_business_detail(bigint) TO authenticated;

-- fn_require_subscription(p_id_business bigint) RETURNS void
--
-- RUNS ON:   both (does nothing on the local server)
-- PURPOSE:   SUBSCRIPTION RULE: on the cloud, refuses the actions an unpaid business may no longer start (a new bill or
--            booking, a new supplier, invoice or product, an online order, a customer's join or chat request, approving an
--            app order) once its paid time has ended (business.subscribed_until, kept by trg_business_subscription_apply).
--            On the local server it returns at once: the local version is free (owner's decision, 2026-11-25).
--            The ONE place the rule is read: every table trigger (fn_require_subscription_row) and every function that
--            refuses an unpaid business calls it, so a later plan limit is added here too.
-- INPUTS:    p_id_business  the business of the write (from the login or the row, never from the app)
-- OUTPUT:    nothing.
-- TABLES:    business (read subscribed_until), filtered by p_id_business
-- LOCKS:     none of its own: every caller holds the business lock (fn_block_on_lockdown / fn_staff_login), the same lock
--            every payment takes before it moves subscribed_until (record_subscription_payment), so it cannot change between
--            this check and the caller's write.
-- CHECKS:    on the cloud (app.origin is not 'local', also when it is empty on hosted Supabase): subscribed_until is later
--            than now (SUBSCRIPTION_EXPIRED). A business that never had a row (NULL) counts as unpaid.
-- CALLED BY: fn_require_subscription_row (the tables' own rule), approve_online_order_cloud
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    SUBSCRIPTION_EXPIRED.

CREATE FUNCTION public.fn_require_subscription(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF pg_catalog.current_setting('app.origin', true) IS DISTINCT FROM 'local'
     AND NOT EXISTS (SELECT 1 FROM public.business WHERE id = p_id_business AND subscribed_until > pg_catalog.now()) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED',
      pg_catalog.format('business %s has no paid time left: subscribe to use this on the cloud', p_id_business), 'business', p_id_business);
  END IF;
END
$$;
ALTER FUNCTION public.fn_require_subscription(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_require_subscription(bigint) FROM PUBLIC;

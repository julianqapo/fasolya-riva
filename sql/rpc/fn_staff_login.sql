-- fn_staff_login(p_permission text, p_owner_only boolean DEFAULT false,
--                OUT o_id_business bigint, OUT o_id_staff bigint, OUT o_is_admin boolean)
--
-- RUNS ON:   both
-- PURPOSE:   The first line of every staff function: reads the business and the staff member from
--            the login (never from inputs, RPC ONLY RULE), takes the business lock
--            (fn_block_on_lockdown), then checks on EVERY call that the caller is still an active
--            staff member and holds the permission (STAFF STILL ACTIVE RULE). The owner holds every
--            permission. One function so no staff function can forget a step.
-- INPUTS:    p_permission  the access_list.code the action needs, or NULL when any active staff
--                          member may do it
--            p_owner_only  true = only the owner (add / change staff, currencies and rates, …)
-- OUTPUT:    the caller's business, staff id, and whether they are the owner.
-- TABLES:    staff (read FOR SHARE), access_permission and access_list (read)
-- LOCKS:     the business lock (fn_block_on_lockdown), then the caller's staff row FOR SHARE (a
--            removal saved at the same second waits, or this action waits for it).
-- CHECKS:    a staff login (NO_PERMISSION); the staff row exists in this business, active and not
--            removed (STAFF_INACTIVE); a POS token issued after the last login change, with iat and exp, for
--            12 hours at most (LOGIN_AGAIN, STAFF TOKEN RULE); owner when owner only, or the permission switched on
--            (NO_PERMISSION).
-- CALLED BY: every staff function.
-- ACCESS:    internal. SET search_path = ''.
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN (cloud: an owner's Supabase login whose email is no longer
--            business.email, OWNER EMAIL CHANGE RULE), and those of fn_block_on_lockdown.

CREATE FUNCTION public.fn_staff_login(p_permission text, p_owner_only boolean DEFAULT false,
  OUT o_id_business bigint, OUT o_id_staff bigint, OUT o_is_admin boolean)
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_active boolean;
  v_deleted boolean;
  v_valid_from timestamptz;
BEGIN
  o_id_business := NULLIF(v_claims ->> 'id_business', '')::bigint;
  o_id_staff    := NULLIF(v_claims ->> 'id_staff', '')::bigint;
  IF o_id_business IS NULL OR o_id_staff IS NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a staff login', NULL, NULL);
  END IF;
  PERFORM public.fn_block_on_lockdown(o_id_business);
  SELECT is_admin, is_active, is_deleted, login_valid_from INTO o_is_admin, v_active, v_deleted, v_valid_from
    FROM public.staff WHERE id_business = o_id_business AND id = o_id_staff FOR SHARE;
  IF NOT FOUND OR NOT v_active OR v_deleted THEN
    PERFORM public.fn_raise('STAFF_INACTIVE', pg_catalog.format('staff %s.%s is not active', o_id_business, o_id_staff), 'staff', o_id_staff);
  END IF;
  -- STAFF TOKEN RULE: a POS token older than the last password / username change or suspension, without iat / exp,
  -- or longer than 12 hours is refused, so that device logs in again
  IF public.fn_staff_token_stale(v_valid_from) THEN
    PERFORM public.fn_raise('LOGIN_AGAIN', 'your login changed or expired: log in again', 'staff', o_id_staff);
  END IF;
  -- OWNER EMAIL CHANGE RULE: on the cloud, an owner's Supabase login whose email is no longer business.email (the
  -- email was changed) is refused at once, so every device must log in again with the new email. A POS login carries
  -- no email and is not affected. The local copy of business is not synced, so this is checked only on the cloud.
  IF o_is_admin AND v_claims ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
     AND pg_catalog.lower(v_claims ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = o_id_business) THEN
    PERFORM public.fn_raise('LOGIN_AGAIN', 'your email was changed: log in again with the new one', 'staff', o_id_staff);
  END IF;
  IF o_is_admin THEN
    RETURN;   -- the owner holds every permission
  END IF;
  IF p_owner_only THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'only the owner may do this', 'staff', o_id_staff);
  END IF;
  IF p_permission IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.access_permission ap
         JOIN public.access_list al ON al.id = ap.id_access_list
        WHERE ap.id_business = o_id_business AND ap.id_staff = o_id_staff
          AND al.code = p_permission AND ap.is_active) THEN
    PERFORM public.fn_raise('NO_PERMISSION', pg_catalog.format('permission %s needed', p_permission), 'staff', o_id_staff);
  END IF;
END
$$;
ALTER FUNCTION public.fn_staff_login(text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_login(text, boolean) FROM PUBLIC;

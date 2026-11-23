-- 0049_old_owner_email_logged_out
--
-- RUNS ON: both
-- WHAT:    fn_staff_login refuses (LOGIN_AGAIN), and fn_rls_staff_business / fn_rls_staff_business_with read nothing for, an
--          owner's Supabase login whose email is no longer business.email. Only on the cloud (where business_email_change
--          exists, 0050); a POS login carries no email and is not affected.
-- WHY:     OWNER EMAIL CHANGE RULE: once the email changes, the owner is logged out at once on every device and logs in
--          again with the new email. Example: Riva changes her email at 10:00; her tablet, still logged in with the old
--          email, is refused on its next tap instead of working for up to an hour.
-- MATCHES: sql/rpc/fn_staff_login.sql, fn_rls_staff_business.sql, fn_rls_staff_business_with.sql

CREATE OR REPLACE FUNCTION public.fn_staff_login(p_permission text, p_owner_only boolean DEFAULT false,
  OUT o_id_business bigint, OUT o_id_staff bigint, OUT o_is_admin boolean)
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_active boolean;
  v_deleted boolean;
BEGIN
  o_id_business := NULLIF(v_claims ->> 'id_business', '')::bigint;
  o_id_staff    := NULLIF(v_claims ->> 'id_staff', '')::bigint;
  IF o_id_business IS NULL OR o_id_staff IS NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a staff login', NULL, NULL);
  END IF;
  PERFORM public.fn_block_on_lockdown(o_id_business);
  SELECT is_admin, is_active, is_deleted INTO o_is_admin, v_active, v_deleted
    FROM public.staff WHERE id_business = o_id_business AND id = o_id_staff FOR SHARE;
  IF NOT FOUND OR NOT v_active OR v_deleted THEN
    PERFORM public.fn_raise('STAFF_INACTIVE', pg_catalog.format('staff %s.%s is not active', o_id_business, o_id_staff), 'staff', o_id_staff);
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

CREATE OR REPLACE FUNCTION public.fn_rls_staff_business()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.staff s
   WHERE s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id = NULLIF(auth.jwt() ->> 'id_staff', '')::bigint
     AND s.is_active AND NOT s.is_deleted
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
$$;

CREATE OR REPLACE FUNCTION public.fn_rls_staff_business_with(p_codes text[])
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id_business FROM public.staff s
   WHERE s.id_business = NULLIF(auth.jwt() ->> 'id_business', '')::bigint
     AND s.id = NULLIF(auth.jwt() ->> 'id_staff', '')::bigint
     AND s.is_active AND NOT s.is_deleted
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
     AND (s.is_admin OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                                 WHERE ap.id_business = s.id_business AND ap.id_staff = s.id AND ap.is_active AND al.code = ANY (p_codes)))
$$;

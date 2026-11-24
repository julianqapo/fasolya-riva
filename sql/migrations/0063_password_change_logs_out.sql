-- 0063_password_change_logs_out
--
-- RUNS ON: both
-- WHAT:    staff.login_valid_from (new, nullable column; logins may read it like the other staff columns). update_staff
--          sets it to now() when the password or username changes, or the member is suspended or removed.
--          fn_staff_token_stale: a POS token (no email) issued before it, without iat / exp, or lasting more than 12
--          hours is stale. fn_staff_login refuses a stale token (LOGIN_AGAIN); fn_rls_staff_business and
--          fn_rls_staff_business_with give it nothing to read.
-- WHY:     STAFF TOKEN RULE. Changing a password did not end the logins already made with it, and no lifetime was set
--          for staff tokens. Example: a waiter sees Riva type her POS password and logs in with it on his phone; Riva
--          changes the password, but his phone keeps working as the owner until his token expires, which could be days.
--          Now his very next tap answers "log in again", and no POS token lasts longer than one 12-hour shift.
--          The column is new and nullable, so it cannot fail on rows already saved (SAFE CONSTRAINT RULE); an older local
--          server's pushed staff rows leave the cloud's value alone (they do not carry the column).
-- MATCHES: sql/tables/staff.sql, sql/rpc/fn_staff_token_stale.sql, sql/rpc/fn_staff_login.sql,
--          sql/rpc/fn_rls_staff_business.sql, sql/rpc/fn_rls_staff_business_with.sql, sql/rpc/update_staff.sql

ALTER TABLE public.staff ADD COLUMN login_valid_from timestamptz NULL;
-- PASSWORD HASH RULE: a column added to staff is added to the logins' column grant in the same migration
GRANT SELECT (login_valid_from) ON public.staff TO authenticated;

-- rpc/fn_staff_token_stale.sql
CREATE FUNCTION public.fn_staff_token_stale(p_login_valid_from timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT NOT (auth.jwt() ? 'email') AND (
         NOT (auth.jwt() ? 'iat') OR NOT (auth.jwt() ? 'exp')
      OR (auth.jwt() ->> 'exp')::numeric - (auth.jwt() ->> 'iat')::numeric > 12 * 3600
      OR (p_login_valid_from IS NOT NULL
          AND (auth.jwt() ->> 'iat')::numeric < pg_catalog.date_part('epoch', pg_catalog.date_trunc('second', p_login_valid_from))))
$$;
ALTER FUNCTION public.fn_staff_token_stale(timestamptz) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_staff_token_stale(timestamptz) FROM PUBLIC;

-- rpc/fn_staff_login.sql
CREATE OR REPLACE FUNCTION public.fn_staff_login(p_permission text, p_owner_only boolean DEFAULT false,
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

-- rpc/fn_rls_staff_business.sql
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
     -- STAFF TOKEN RULE: a POS token from before the last login change, or without a short lifetime, reads nothing
     AND NOT public.fn_staff_token_stale(s.login_valid_from)
     -- CLOSED BUSINESS RULE: a closed business is read by nobody, also with a login issued before it closed (0058)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
$$;
ALTER FUNCTION public.fn_rls_staff_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business() TO authenticated;

-- rpc/fn_rls_staff_business_with.sql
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
     -- STAFF TOKEN RULE: a POS token from before the last login change, or without a short lifetime, reads nothing
     AND NOT public.fn_staff_token_stale(s.login_valid_from)
     -- CLOSED BUSINESS RULE: a closed business is read by nobody, also with a login issued before it closed (0058)
     AND EXISTS (SELECT 1 FROM public.business b WHERE b.id = s.id_business AND b.closed_at IS NULL)
     -- OWNER EMAIL CHANGE RULE: an owner's login with an old email reads nothing (cloud; a POS login has no email)
     AND NOT (s.is_admin AND auth.jwt() ? 'email' AND pg_catalog.to_regclass('public.business_email_change') IS NOT NULL
              AND pg_catalog.lower(auth.jwt() ->> 'email') IS DISTINCT FROM (SELECT b.email FROM public.business b WHERE b.id = s.id_business))
     AND (s.is_admin OR EXISTS (SELECT 1 FROM public.access_permission ap JOIN public.access_list al ON al.id = ap.id_access_list
                                 WHERE ap.id_business = s.id_business AND ap.id_staff = s.id AND ap.is_active AND al.code = ANY (p_codes)))
$$;
ALTER FUNCTION public.fn_rls_staff_business_with(text[]) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_staff_business_with(text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_staff_business_with(text[]) TO authenticated;

-- rpc/update_staff.sql
CREATE OR REPLACE FUNCTION public.update_staff(p_id_staff bigint, p_username text, p_password text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(s) - 'password_hash' INTO v_old FROM public.staff s WHERE s.id_business = l.o_id_business AND s.id = p_id_staff FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff); END IF;
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NOT NULL THEN PERFORM public.fn_check_password(p_password); END IF;   -- STAFF PASSWORD RULE
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed staff member is not brought back; add them again', 'staff', p_id_staff);
  END IF;
  IF (v_old ->> 'password_hash') IS NULL AND v_old ->> 'username' IS NULL AND p_password IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new login needs a password', 'staff', p_id_staff);
  END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user) AND id <> p_id_staff) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', p_id_staff);
  END IF;
  UPDATE public.staff SET username = v_user,
         password_hash = CASE WHEN p_password IS NULL THEN password_hash ELSE extensions.crypt(p_password, extensions.gen_salt('bf', 10)) END,
         is_deleted = COALESCE(p_is_deleted, is_deleted),
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         -- STAFF TOKEN RULE: a new password or username, a suspension or a removal logs out every device of this person
         login_valid_from = CASE WHEN p_password IS NOT NULL OR v_user IS DISTINCT FROM username
                                   OR (is_active AND NOT (COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted)))
                                 THEN pg_catalog.now() ELSE login_valid_from END
   WHERE id_business = l.o_id_business AND id = p_id_staff;
  v_id := p_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'username', v_user, 'password_changed', p_password IS NOT NULL, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_staff(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) TO authenticated;

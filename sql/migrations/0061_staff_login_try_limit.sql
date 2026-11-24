-- 0061_staff_login_try_limit
--
-- RUNS ON: both
-- WHAT:    The staff and owner POS login gets a home in the database and a limit on wrong tries, and every new password
--          must be strong:
--          - role fasolya_login (NOLOGIN): the login servers' database role. The cloud's staff app server and the local
--            server log in with their own database login that is made a member of it at setup (its password is never in
--            a migration). It may only call check_staff_password.
--          - table login_attempt: one row per wrong try (address, link name, username, time), never a password.
--          - check_staff_password: checks the password against the hash, counts wrong tries per address (5 per address +
--            link name + username, 20 per address, in 15 minutes), clears them after a correct login.
--          - fn_check_password: 8 characters or more (at most 72 bytes), a letter in any language, a number and a
--            special character; add_staff and update_staff (and set_owner_pos_login through it) use it.
--          - cleanup_login_attempts, called by run_daily_jobs: deletes rows older than 24 hours.
-- WHY:     LOGIN TRY LIMIT RULE, STAFF PASSWORD RULE. A 4-character password with no try limit could be guessed from
--          the internet in minutes. Example: Omar types Riva's link name and her username "riva" on restaurant.fasolya.com
--          and tries all 10,000 four-digit PINs; with the owner's POS login he adds himself as staff with every
--          permission. Now his address is stopped after 5 wrong tries, and "1234" can no longer be a password. Riva, on
--          her own phone, is not blocked. The login server also no longer needs a database role that can read password
--          hashes: the function reads them itself (PASSWORD HASH RULE).
--          No business uses the app yet, so there are no old weak passwords to replace.
-- MATCHES: sql/tables/login_attempt.sql, sql/rpc/check_staff_password.sql, sql/rpc/fn_check_password.sql,
--          sql/rpc/cleanup_login_attempts.sql, sql/rpc/add_staff.sql, sql/rpc/update_staff.sql, sql/rpc/run_daily_jobs.sql

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_login') THEN
    CREATE ROLE fasolya_login NOLOGIN;
  END IF;
END $$;
GRANT USAGE ON SCHEMA public TO fasolya_login;
-- the migration login may act as it (on hosted Supabase it is not a superuser; same reason as 0001), so the tests can
-- call the function the way a login server does. Logins (authenticated, anon) get nothing from this.
GRANT fasolya_login TO CURRENT_USER;

-- tables/login_attempt.sql
CREATE TABLE public.login_attempt (
  id                bigserial   NOT NULL,
  ip                inet        NOT NULL,
  organization_slug varchar(40) NOT NULL,
  username          varchar(50) NOT NULL,
  failed_at         timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT login_attempt_pkey PRIMARY KEY (id)
);

CREATE INDEX login_attempt_ip_idx ON public.login_attempt (ip, failed_at);
CREATE INDEX login_attempt_failed_at_idx ON public.login_attempt (failed_at);
ALTER TABLE public.login_attempt ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: no login reads it
-- "May be hard-deleted" list (SOFT-DELETE RULE): rows older than 24 hours, and a pair's rows after a correct login.
GRANT DELETE ON public.login_attempt TO fasolya_api;

-- rpc/fn_check_password.sql
CREATE FUNCTION public.fn_check_password(p_password text)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF p_password IS NULL OR pg_catalog.char_length(p_password) < 8 OR pg_catalog.octet_length(p_password) > 72
     OR p_password !~ '[0-9٠-٩۰-۹]'
     OR p_password !~ '[!-/:-@[-`{-~،؛؟٪٫٬۔]'
     OR p_password !~ '[^[:space:][:cntrl:]0-9٠-٩۰-۹!-/:-@[-`{-~،؛؟٪٫٬۔]' THEN
    PERFORM public.fn_raise('WEAK_PASSWORD',
      'a password has 8 characters or more (at most 72 bytes), with a letter, a number and a special character', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_check_password(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_check_password(text) FROM PUBLIC;

-- rpc/check_staff_password.sql
CREATE FUNCTION public.check_staff_password(p_organization_slug text, p_username text, p_password text, p_ip inet)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_slug text := pg_catalog.left(pg_catalog.lower(pg_catalog.btrim(COALESCE(p_organization_slug, ''))), 40);
  v_user text := pg_catalog.left(pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, ''))), 50);
  v_since timestamptz := pg_catalog.now() - interval '15 minutes';
  v_retry timestamptz; v_biz bigint; v_closed timestamptz; s record; v_hash text;
BEGIN
  IF p_ip IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'the login server must send the address', 'login_attempt', NULL); END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('login_attempt'), pg_catalog.hashtext(pg_catalog.host(p_ip)));

  -- LOGIN TRY LIMIT RULE: at most 5 wrong tries per address + link name + username, and 20 per address, in any 15 minutes
  SELECT failed_at + interval '15 minutes' INTO v_retry FROM public.login_attempt
   WHERE ip = p_ip AND organization_slug = v_slug AND username = v_user AND failed_at > v_since
   ORDER BY failed_at DESC OFFSET 4 LIMIT 1;
  IF v_retry IS NULL THEN
    SELECT failed_at + interval '15 minutes' INTO v_retry FROM public.login_attempt
     WHERE ip = p_ip AND failed_at > v_since ORDER BY failed_at DESC OFFSET 19 LIMIT 1;
  END IF;
  IF v_retry IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'LOGIN_BLOCKED', 'retry_after', v_retry);
  END IF;

  SELECT b.id, b.closed_at INTO v_biz, v_closed FROM public.business b WHERE b.organization_slug = v_slug;
  SELECT st.id, st.is_admin, st.is_active, st.password_hash INTO s FROM public.staff st
   WHERE st.id_business = v_biz AND st.username = v_user AND NOT st.is_deleted;
  -- bcrypt runs every time, also when nobody has this username or no password was sent, so the reply takes the same
  -- time; a stored value that is not a bcrypt hash never matches (it cannot come from add_staff or update_staff)
  v_hash := CASE WHEN s.password_hash ~ '^\$2[abxy]\$[0-9]{2}\$' THEN s.password_hash END;
  IF (extensions.crypt(COALESCE(p_password, ''), COALESCE(v_hash, extensions.gen_salt('bf', 10))) = v_hash
      AND p_password IS NOT NULL) IS NOT TRUE THEN
    INSERT INTO public.login_attempt (ip, organization_slug, username) VALUES (p_ip, v_slug, v_user);
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'WRONG_LOGIN');
  END IF;

  -- the right password: this address's wrong tries for this login no longer count
  DELETE FROM public.login_attempt WHERE ip = p_ip AND organization_slug = v_slug AND username = v_user;
  IF v_closed IS NOT NULL THEN RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'BUSINESS_CLOSED'); END IF;
  IF NOT s.is_active THEN RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'STAFF_INACTIVE'); END IF;
  RETURN pg_catalog.jsonb_build_object('ok', true, 'id_business', v_biz, 'id_staff', s.id, 'is_admin', s.is_admin);
END
$$;
ALTER FUNCTION public.check_staff_password(text, text, text, inet) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_staff_password(text, text, text, inet) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_staff_password(text, text, text, inet) TO fasolya_login;

-- rpc/cleanup_login_attempts.sql
CREATE FUNCTION public.cleanup_login_attempts()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_n integer;
BEGIN
  DELETE FROM public.login_attempt WHERE failed_at < pg_catalog.now() - interval '24 hours';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END
$$;
ALTER FUNCTION public.cleanup_login_attempts() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.cleanup_login_attempts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cleanup_login_attempts() TO fasolya_local_server;

-- rpc/add_staff.sql
CREATE OR REPLACE FUNCTION public.add_staff(p_username text, p_password text, p_theme_id text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', NULL); END IF;
  PERFORM public.fn_check_password(p_password);   -- STAFF PASSWORD RULE
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user)) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', NULL);
  END IF;
  INSERT INTO public.staff (id_business, username, password_hash, theme_id)
  VALUES (l.o_id_business, v_user, extensions.crypt(p_password, extensions.gen_salt('bf', 10)), p_theme_id) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'insert', pg_catalog.jsonb_build_object('username', v_user), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_staff(text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_staff(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_staff(text, text, text) TO authenticated;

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
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted)
   WHERE id_business = l.o_id_business AND id = p_id_staff;
  v_id := p_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'username', v_user, 'password_changed', p_password IS NOT NULL, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_staff(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) TO authenticated;

-- rpc/run_daily_jobs.sql
CREATE OR REPLACE PROCEDURE public.run_daily_jobs()
LANGUAGE plpgsql
AS $$
DECLARE b record; v_last date; v_yesterday date; k text; r record;
BEGIN
  FOR b IN SELECT id FROM public.business
            WHERE closed_at IS NULL
              AND (CASE pg_catalog.current_setting('app.origin', true) WHEN 'local' THEN sync_type = 'hybrid' ELSE sync_type = 'cloud' END)
            ORDER BY id LOOP
    v_yesterday := public.fn_business_today(b.id) - 1;
    INSERT INTO public.daily_job_run (id_business, last_day) VALUES (b.id, v_yesterday - 1) ON CONFLICT (id_business) DO NOTHING;
    COMMIT;
    SELECT last_day INTO v_last FROM public.daily_job_run WHERE id_business = b.id FOR UPDATE SKIP LOCKED;
    IF v_last IS NULL OR v_last >= v_yesterday THEN
      COMMIT;
      CONTINUE;
    END IF;
    -- FULL RECOUNT RULE, in RUN ORDER; each fix commits on its own (RECOUNT UNDER LOCK RULE)
    FOREACH k IN ARRAY ARRAY['batch', 'product', 'bill', 'invoice', 'supplier_summary', 'customer', 'summary'] LOOP
      FOR r IN SELECT id FROM public.fn_reconcile_find(b.id, k) LOOP
        PERFORM public.fn_reconcile_fix(b.id, k, r.id);
        COMMIT;
      END LOOP;
    END LOOP;
    PERFORM public.make_monthly_snapshots(b.id);
    UPDATE public.daily_job_run SET last_day = v_yesterday, updated_at = pg_catalog.now() WHERE id_business = b.id;
    COMMIT;
  END LOOP;
  PERFORM public.cleanup_request_keys();
  PERFORM public.cleanup_login_attempts();
  COMMIT;
END
$$;
ALTER PROCEDURE public.run_daily_jobs() OWNER TO CURRENT_USER;
REVOKE ALL ON PROCEDURE public.run_daily_jobs() FROM PUBLIC;

-- 0400_login_knows_the_tablet
--
-- RUNS ON: both
-- WHAT:    LOGIN TRY LIMIT RULE point 7: a tablet a person uses is known by its own name too, not only by its address.
--          check_staff_password gets one more input, p_device (optional): the random name the tablet's browser made for itself
--          once and keeps. A right login on a shop PC keeps its fingerprint (login_attempt.device, SHA-256, never the name),
--          and a username being guessed is not slowed on a tablet with that name. The address still counts as before.
-- WHY:     Review, 2026-12-22: the tablet was known by its address alone, and the router changes addresses. Example: someone
--          on the Wi-Fi guesses "omar" and takes each minute's one try; after a power cut the router gives every tablet a new
--          address, none is known any more, and Omar cannot log in anywhere for as long as the guessing runs.
-- SAFE:    One empty column and a check every existing row passes (NOT VALID: SAFE CONSTRAINT RULE). The function's four
--          inputs keep their places and the new one has a default (Going back): the cloud's signing function and a shop PC
--          one version back call it with four and work as before. The old function is dropped first, since a new input
--          makes a new function. On the cloud nothing is kept: no right login is written there.
-- MATCHES: sql/tables/login_attempt.sql, sql/rpc/check_staff_password.sql
-- TESTS:   sql_test/attack/130_login_guessing.sql (W11, W12)

ALTER TABLE public.login_attempt ADD COLUMN device text NULL;
ALTER TABLE public.login_attempt ADD CONSTRAINT login_attempt_device_check
  CHECK (device IS NULL OR (succeeded AND device ~ '^[0-9a-f]{64}$')) NOT VALID;

-- sql/rpc/check_staff_password.sql
DROP FUNCTION public.check_staff_password(text, text, text, inet);

CREATE FUNCTION public.check_staff_password(p_organization_slug text, p_username text, p_password text, p_ip inet, p_device text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_slug text := pg_catalog.left(pg_catalog.lower(pg_catalog.btrim(COALESCE(p_organization_slug, ''))), 40);
  v_user text := pg_catalog.left(pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, ''))), 50);
  v_since timestamptz := pg_catalog.now() - interval '15 minutes';
  v_local boolean := COALESCE(pg_catalog.current_setting('app.origin', true), '') = 'local';   -- the shop's own network
  -- the tablet's own name, as its fingerprint; what is not such a name counts as none, so it never fails a login
  v_device text := CASE WHEN p_device ~ '^[A-Za-z0-9_-]{16,64}$'
                        THEN pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(p_device, 'UTF8')), 'hex') END;
  v_retry timestamptz; v_biz bigint; v_closed timestamptz; s record; v_hash text;
BEGIN
  IF p_ip IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'the login server must send the address', 'login_attempt', NULL); END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('login_attempt'), pg_catalog.hashtext(pg_catalog.host(p_ip)));

  -- LOGIN TRY LIMIT RULE: at most 5 wrong tries per address + link name + username, and 20 per address, in any 15 minutes
  SELECT failed_at + interval '15 minutes' INTO v_retry FROM public.login_attempt
   WHERE ip = p_ip AND organization_slug = v_slug AND username = v_user AND NOT succeeded AND failed_at > v_since
   ORDER BY failed_at DESC OFFSET 4 LIMIT 1;
  IF v_retry IS NULL THEN
    SELECT failed_at + interval '15 minutes' INTO v_retry FROM public.login_attempt
     WHERE ip = p_ip AND NOT succeeded AND failed_at > v_since ORDER BY failed_at DESC OFFSET 19 LIMIT 1;
  END IF;
  IF v_retry IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'LOGIN_BLOCKED', 'retry_after', v_retry);
  END IF;

  -- point 7 (0397), the shop's network only: there anyone can take a new address after every 5 tries, so a username guessed 20
  -- times in 15 minutes gets one try a minute, except on a tablet that same username logged in on. The same username: else a
  -- waiter would log in as himself from each new address to earn 5 more guesses at the owner's password there.
  -- A row from the future (the PC's clock was wrong and is right again) never counts, or it would slow the login for days.
  -- The tablet is known by its address or by its own name (0400): the router gives tablets new addresses (after a power
  -- cut, all of them), and by the address alone the person then waited for as long as somebody took each minute's try
  IF v_local AND NOT EXISTS (SELECT 1 FROM public.login_attempt
                              WHERE organization_slug = v_slug AND username = v_user AND succeeded
                                AND (ip = p_ip OR device = v_device)
                                AND failed_at > pg_catalog.now() - interval '7 days') THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('login_attempt_name'), pg_catalog.hashtext(v_slug || '/' || v_user));
    SELECT CASE WHEN COUNT(*) >= 20 THEN MAX(failed_at) + interval '1 minute' END INTO v_retry FROM public.login_attempt
     WHERE organization_slug = v_slug AND username = v_user AND NOT succeeded
       AND failed_at > v_since AND failed_at < pg_catalog.now() + interval '1 minute';
    IF v_retry > pg_catalog.now() THEN
      RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'LOGIN_SLOWED', 'retry_after', v_retry);
    END IF;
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

  -- the right password: this address's wrong tries for this login no longer count, and this tablet's last right login
  -- makes room for the new one (one row per person and tablet). Another tablet's row at this address stays: two tablets
  -- that share a username and swapped addresses must both stay known
  DELETE FROM public.login_attempt WHERE organization_slug = v_slug AND username = v_user
     AND ((ip = p_ip AND (NOT succeeded OR device IS NULL)) OR (succeeded AND device = v_device));
  IF v_closed IS NOT NULL THEN RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'BUSINESS_CLOSED'); END IF;
  IF NOT s.is_active THEN RETURN pg_catalog.jsonb_build_object('ok', false, 'code', 'STAFF_INACTIVE'); END IF;
  -- the shop's network only: this person uses this tablet (point 7). The cloud keeps no address of a right login
  IF v_local THEN
    INSERT INTO public.login_attempt (ip, organization_slug, username, succeeded, device) VALUES (p_ip, v_slug, v_user, true, v_device);
  END IF;
  RETURN pg_catalog.jsonb_build_object('ok', true, 'id_business', v_biz, 'id_staff', s.id, 'is_admin', s.is_admin);
END
$$;
ALTER FUNCTION public.check_staff_password(text, text, text, inet, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.check_staff_password(text, text, text, inet, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.check_staff_password(text, text, text, inet, text) TO fasolya_login;

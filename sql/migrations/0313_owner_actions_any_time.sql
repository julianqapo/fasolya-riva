-- 0313_owner_actions_any_time
--
-- RUNS ON: cloud
-- WHAT:    OWNER REAUTH RULE: fn_owner_reauth, which the owner's six most dangerous cloud actions ask first (approve a shop PC,
--          switch to the shop PC or move back to the cloud, go back to the cloud during a switch, a new shop PC password,
--          change the email, close the business), takes the owner's email login at any time; it no longer asks for one made
--          in the last 10 minutes. The owner's POS login is still refused, now with EMAIL_LOGIN_NEEDED, the code payment
--          accounts already answer (0310), so one cause has one code (CLEAR ERRORS); REAUTH_NEEDED is no longer raised.
-- WHY:     Owner, 2026-12-13: "Drop it too", after payment accounts stopped asking (0310). Example: Riva, signed in since
--          9 am, taps Approve on her new shop PC at 6 pm and is told to sign in again within 10 minutes. A waiter who saw
--          the owner's POS password still cannot approve his laptop or close the business: the POS login has no email code.
--          Accepted by the owner: someone holding Riva's unlocked phone, signed in, can now do these without a new code.
-- SAFE:    The same functions with the same inputs, replaced; no table changes. Cloud only, as the functions.
-- MATCHES: sql/rpc/fn_owner_reauth.sql; the comment on the login check in sql/rpc/request_email_change.sql,
--          approve_local_server.sql, close_business.sql, go_back_to_cloud.sql, request_mode_switch.sql and
--          request_owner_pos_password.sql (the six, replaced as they are); sql/RULES.md OWNER REAUTH RULE, OWNER EMAIL
--          CHANGE RULE point 1, OWNER PASSWORD FROM THE CLOUD RULE point 1, SERVER APPROVAL RULE

-- rpc/fn_owner_reauth.sql
CREATE OR REPLACE FUNCTION public.fn_owner_reauth()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
       SELECT 1 FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array'
                                                          THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
        WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'only the owner''s email login may do this, never the POS login', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_owner_reauth() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_owner_reauth() FROM PUBLIC;

-- rpc/request_email_change.sql: only the comment on its login check changes (it said "made just now")
CREATE OR REPLACE FUNCTION public.request_email_change(p_request_key uuid, p_new_email text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_email text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_new_email, '')));
  v_exp timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  -- the owner's own Supabase login with an email code, at any time (a POS login has no amr): someone who saw the POS
  -- password cannot change the email (OWNER REAUTH RULE, 0313)
  PERFORM public.fn_owner_reauth();
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'request_email_change', pg_catalog.jsonb_build_object('e', pg_catalog.md5(v_email)));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.char_length(v_email) > 320 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'type a valid email', 'business_email_change', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND email = v_email) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this is already the business''s email', 'business', l.o_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  -- a newer request replaces the open one (compare-and-set), so only the newest can be confirmed
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND status = 'pending';
  v_exp := pg_catalog.now() + interval '1 hour';
  INSERT INTO public.business_email_change (id_business, id_staff, new_email, expires_at)
  VALUES (l.o_id_business, l.o_id_staff, v_email, v_exp) RETURNING id INTO v_id;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_email_change', v_id, 'insert', pg_catalog.jsonb_build_object('email_change', 'requested'), l.o_id_staff, NULL);
  END IF;
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id, 'expires_at', v_exp));
END
$$;
ALTER FUNCTION public.request_email_change(uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_email_change(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_email_change(uuid, text) TO authenticated;


-- rpc/approve_local_server.sql: only the comment on its login check changes (it said "in the last 10 minutes")
CREATE OR REPLACE FUNCTION public.approve_local_server(p_id_local_server uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old_server uuid; v_pending uuid;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  SELECT id_local_server, pending_local_server INTO v_old_server, v_pending FROM public.business_sync WHERE id_business = l.o_id_business FOR UPDATE;
  -- SERVER APPROVAL RULE: only the PC that is waiting, and the one the owner saw (a newer request replaced it otherwise)
  IF p_id_local_server IS NULL OR p_id_local_server IS DISTINCT FROM v_pending THEN
    PERFORM public.fn_raise('SERVER_NOT_PENDING', 'this PC is not the one waiting for approval', 'business_sync', l.o_id_business);
  END IF;
  BEGIN
    UPDATE public.business_sync SET id_local_server = p_id_local_server, server_approved_at = pg_catalog.now(), last_applied_queue_id = NULL,
           pending_local_server = NULL, pending_requested_by = NULL, pending_requested_at = NULL, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('SERVER_ELSEWHERE', 'this PC is already another business''s server', 'business_sync', l.o_id_business);
  END;
  -- the record (0048): a Log row where the cloud's Log takes writes (cloud mode); server_approved_at always
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('id_local_server', pg_catalog.jsonb_build_object('old_value', v_old_server, 'new_value', p_id_local_server)), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('id_local_server', p_id_local_server);
END
$$;
ALTER FUNCTION public.approve_local_server(uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_local_server(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_local_server(uuid) TO authenticated;

-- rpc/close_business.sql: only the comment on its login check changes (it said "in the last 10 minutes")
CREATE OR REPLACE FUNCTION public.close_business()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  -- the record (0048), before closing: once closed_at is set every write of the business is refused
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business', l.o_id_business, 'update', pg_catalog.jsonb_build_object('closed', true), l.o_id_staff, NULL);
  END IF;
  UPDATE public.business SET closed_at = pg_catalog.now() WHERE id = l.o_id_business AND closed_at IS NULL AND sync_type = 'cloud';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'switch the business to cloud mode first', 'business', l.o_id_business); END IF;
  RETURN pg_catalog.jsonb_build_object('closed', true);
END
$$;
ALTER FUNCTION public.close_business() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.close_business() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_business() TO authenticated;

-- rpc/go_back_to_cloud.sql: only the comment on its login check changes (it said "in the last 10 minutes")
CREATE OR REPLACE FUNCTION public.go_back_to_cloud()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  UPDATE public.business_sync SET switch_requested_to = NULL, id_local_server = NULL, updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND switch_requested_to = 'hybrid';
  IF NOT FOUND THEN PERFORM public.fn_raise('INVALID_VALUE', 'no switch to hybrid is in progress', 'business_sync', l.o_id_business); END IF;
  PERFORM public.fn_move_cloud_counters(l.o_id_business);   -- rows already pushed keep their ids (0142)
  UPDATE public.business SET sync_type = 'cloud' WHERE id = l.o_id_business;
  -- the record (0048): written after sync_type is 'cloud' again, so the cloud's Log takes it
  PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
    pg_catalog.jsonb_build_object('sync_type', 'cloud', 'switch_cancelled', true), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('sync_type', 'cloud');
END
$$;
ALTER FUNCTION public.go_back_to_cloud() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.go_back_to_cloud() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.go_back_to_cloud() TO authenticated;

-- rpc/request_mode_switch.sql: only the comment on its login check changes (it said "in the last 10 minutes")
CREATE OR REPLACE FUNCTION public.request_mode_switch(p_to public.sync_type)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_mode public.sync_type;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login

  SELECT sync_type INTO v_mode FROM public.business WHERE id = l.o_id_business;
  IF p_to IS NULL OR p_to = v_mode THEN PERFORM public.fn_raise('INVALID_VALUE', 'the business is already in this mode', 'business', l.o_id_business); END IF;
  IF p_to = 'hybrid' AND NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND is_admin AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your POS username and password first', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.business_sync SET switch_requested_to = p_to::text, switch_requested_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business;
  -- the record (0048): a Log row in cloud mode (a request to hybrid); switch_requested_at always
  IF v_mode = 'cloud' THEN
    PERFORM public.fn_log(l.o_id_business, 'business_sync', l.o_id_business, 'update',
      pg_catalog.jsonb_build_object('switch_requested_to', p_to), l.o_id_staff, NULL);
  END IF;
  RETURN pg_catalog.jsonb_build_object('switch_requested_to', p_to);
END
$$;
ALTER FUNCTION public.request_mode_switch(public.sync_type) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_mode_switch(public.sync_type) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_mode_switch(public.sync_type) TO authenticated;

-- rpc/request_owner_pos_password.sql: only the comment on its login check changes (it said "in the last 10 minutes")
CREATE OR REPLACE FUNCTION public.request_owner_pos_password(p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_at timestamptz := pg_catalog.now();
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) <> 'hybrid' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'on the cloud, change it with your username and password login', 'business', l.o_id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND id = l.o_id_staff AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your username and password login first', 'staff', l.o_id_staff);
  END IF;
  PERFORM public.fn_check_password(p_password);   -- STAFF PASSWORD RULE
  UPDATE public.business_sync SET pos_reset_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 10)), pos_reset_at = v_at,
         updated_at = v_at
   WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('requested_at', v_at);
END
$$;
ALTER FUNCTION public.request_owner_pos_password(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_owner_pos_password(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_owner_pos_password(text) TO authenticated;

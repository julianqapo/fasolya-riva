-- 0391_admin_delete_admin
--
-- RUNS ON: cloud
-- WHAT:    An admin can delete another admin (admin_delete_admin): gone from the admin app's list and refused from their next
--          call, as a switched-off admin is, their devices forgotten; the row stays (admin_user.deleted_at), so admin_action
--          keeps who did what. support@fasolya.com can never be switched off or deleted (ADMIN_KEPT; the table refuses it:
--          admin_user_kept_check). A deleted admin added again is on the list again (admin_add_admin). The admin list says
--          which admin is kept (admin_list_admins: "kept").
-- WHY:     Owner, 2026-12-20: "add a button to delete an admin, but never allow support@fasolya.com to be deleted; once
--          deleted, it should immediately lose access". Example: Omar leaves the company; support deletes him, and his
--          laptop, still open on Businesses, shows the login at its next read.
-- SAFE:    A new column (NULL for every saved row). The rules are added NOT VALID after the rows that break them are
--          repaired: support@fasolya.com is switched on again if it was off (it is the admin that must always get in). The
--          action list is made wider (dropped and added again NOT VALID: no saved row can break it). The functions keep their
--          inputs; admin_list_admins only adds "kept".
-- MATCHES: sql/tables/admin_user.sql, sql/tables/admin_action.sql, sql/rpc/admin_delete_admin.sql,
--          sql/rpc/admin_disable_admin.sql, sql/rpc/admin_list_admins.sql, sql/rpc/admin_add_admin.sql
-- TESTS:   sql_test/attack/125_admin_delete.sql

ALTER TABLE public.admin_user ADD COLUMN deleted_at timestamptz NULL;
UPDATE public.admin_user SET disabled_at = NULL WHERE email = 'support@fasolya.com' AND disabled_at IS NOT NULL;
ALTER TABLE public.admin_user ADD CONSTRAINT admin_user_deleted_check
  CHECK (deleted_at IS NULL OR (disabled_at IS NOT NULL AND deleted_at >= created_at)) NOT VALID;
ALTER TABLE public.admin_user ADD CONSTRAINT admin_user_kept_check
  CHECK (email <> 'support@fasolya.com' OR (disabled_at IS NULL AND deleted_at IS NULL)) NOT VALID;

ALTER TABLE public.admin_action DROP CONSTRAINT admin_action_action_check;
ALTER TABLE public.admin_action ADD CONSTRAINT admin_action_action_check CHECK (action IN ('add_month', 'reverse_month', 'add_admin',
  'disable_admin', 'delete_admin', 'add_alert_email', 'remove_alert_email')) NOT VALID;

-- sql/rpc/admin_delete_admin.sql
CREATE FUNCTION public.admin_delete_admin(p_id_admin_user bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); r record;
BEGIN
  IF NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a reason of 3 to 500 characters', 'admin_user', p_id_admin_user);
  END IF;
  IF p_id_admin_user = v_me THEN
    PERFORM public.fn_raise('ADMIN_SELF', 'an admin cannot delete themself', 'admin_user', v_me);
  END IF;
  SELECT id, email, deleted_at INTO r FROM public.admin_user WHERE id = p_id_admin_user FOR UPDATE;
  IF r.id IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such admin', 'admin_user', p_id_admin_user);
  END IF;
  IF r.email = 'support@fasolya.com' THEN
    PERFORM public.fn_raise('ADMIN_KEPT', 'support@fasolya.com is never switched off or deleted', 'admin_user', r.id);
  END IF;
  IF r.deleted_at IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  END IF;
  UPDATE public.admin_user SET disabled_at = COALESCE(disabled_at, pg_catalog.now()), deleted_at = pg_catalog.now() WHERE id = r.id;
  DELETE FROM public.admin_push_subscription WHERE id_admin_user = r.id;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'delete_admin', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_user', r.id));
  RETURN pg_catalog.jsonb_build_object('id', r.id);
END
$$;
ALTER FUNCTION public.admin_delete_admin(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_delete_admin(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_delete_admin(bigint, text) TO authenticated;

-- sql/rpc/admin_disable_admin.sql
CREATE OR REPLACE FUNCTION public.admin_disable_admin(p_id_admin_user bigint, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); r record;
BEGIN
  IF NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a reason of 3 to 500 characters', 'admin_user', p_id_admin_user);
  END IF;
  IF p_id_admin_user = v_me THEN
    PERFORM public.fn_raise('ADMIN_SELF', 'an admin cannot switch themself off', 'admin_user', v_me);
  END IF;
  SELECT id, email, disabled_at INTO r FROM public.admin_user WHERE id = p_id_admin_user FOR UPDATE;
  IF r.id IS NULL THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such admin', 'admin_user', p_id_admin_user);
  END IF;
  IF r.email = 'support@fasolya.com' THEN
    PERFORM public.fn_raise('ADMIN_KEPT', 'support@fasolya.com is never switched off or deleted', 'admin_user', r.id);
  END IF;
  IF r.disabled_at IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  END IF;
  UPDATE public.admin_user SET disabled_at = pg_catalog.now() WHERE id = r.id;
  DELETE FROM public.admin_push_subscription WHERE id_admin_user = r.id;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'disable_admin', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_user', r.id));
  RETURN pg_catalog.jsonb_build_object('id', r.id);
END
$$;
ALTER FUNCTION public.admin_disable_admin(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_disable_admin(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_disable_admin(bigint, text) TO authenticated;

-- sql/rpc/admin_list_admins.sql
CREATE OR REPLACE FUNCTION public.admin_list_admins()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(false);
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', a.id, 'email', a.email, 'created_at', a.created_at,
            'disabled_at', a.disabled_at, 'signed_in', a.id_auth_user IS NOT NULL, 'me', a.id = v_me,
            'kept', a.email = 'support@fasolya.com') ORDER BY a.email)
     FROM public.admin_user a WHERE a.deleted_at IS NULL), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.admin_list_admins() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_list_admins() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_admins() TO authenticated;

-- sql/rpc/admin_add_admin.sql
CREATE OR REPLACE FUNCTION public.admin_add_admin(p_email text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me bigint := public.fn_admin_login(true); v_email text := pg_catalog.lower(pg_catalog.btrim(p_email)); r record; v_id bigint;
BEGIN
  IF NOT public.fn_admin_text_ok('email', p_email) OR NOT public.fn_admin_text_ok('reason', p_reason) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an email, and a reason of 3 to 500 characters', 'admin_user', NULL);
  END IF;
  SELECT id, disabled_at INTO r FROM public.admin_user WHERE email = v_email FOR UPDATE;
  IF r.id IS NOT NULL AND r.disabled_at IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('id', r.id, 'already', true);
  ELSIF r.id IS NOT NULL THEN
    UPDATE public.admin_user SET disabled_at = NULL, deleted_at = NULL, id_auth_user = NULL WHERE id = r.id;
    v_id := r.id;
  ELSE
    INSERT INTO public.admin_user (email) VALUES (v_email) RETURNING id INTO v_id;
  END IF;
  INSERT INTO public.admin_action (id_admin_user, action, reason, details)
  VALUES (v_me, 'add_admin', pg_catalog.btrim(p_reason), pg_catalog.jsonb_build_object('id_admin_user', v_id));
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.admin_add_admin(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.admin_add_admin(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_add_admin(text, text) TO authenticated;

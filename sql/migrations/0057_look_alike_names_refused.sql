-- 0057_look_alike_names_refused
--
-- RUNS ON: both
-- WHAT:    create_supplier and update_supplier refuse an active supplier's email that differs from another of the business
--          only by capital letters (EMAIL_TAKEN, LOOK-ALIKE NAME RULE); the email is still saved as typed. add_staff and
--          update_staff, which already save usernames in lowercase, also compare ignoring capitals. Step 1 of the SAFE
--          CONSTRAINT RULE: the supplier table's own lower-case unique index comes in a later update (pending-issues.md).
-- WHY:     Owner's decision, 2026-11-22. Example: Al-Noor was entered as sales@noor.com and again as Sales@Noor.com; its
--          invoices and debt were split over two suppliers. Found by the attack plan, round 2 (G7).
-- MATCHES: sql/rpc/add_staff.sql, update_staff.sql, create_supplier.sql, update_supplier.sql; sql/RULES.md LOOK-ALIKE NAME RULE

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
  IF p_password IS NOT NULL AND pg_catalog.char_length(p_password) < 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a password has at least 4 characters', 'staff', NULL);
  END IF;
  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', NULL); END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND pg_catalog.lower(username) = pg_catalog.lower(v_user)) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', NULL);
  END IF;
  INSERT INTO public.staff (id_business, username, password_hash, theme_id)
  VALUES (l.o_id_business, v_user, extensions.crypt(p_password, extensions.gen_salt('bf', 10)), p_theme_id) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'insert', pg_catalog.jsonb_build_object('username', v_user), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;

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
  IF p_password IS NOT NULL AND pg_catalog.char_length(p_password) < 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a password has at least 4 characters', 'staff', NULL);
  END IF;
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

CREATE OR REPLACE FUNCTION public.create_supplier(p_request_key uuid, p_name text, p_email text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_supplier', pg_catalog.jsonb_build_object('n', p_name, 'e', p_email));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND pg_catalog.lower(email) = pg_catalog.lower(p_email) AND NOT is_deleted) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', NULL);
  END IF;
  INSERT INTO public.supplier (id_business, name, email) VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(p_email, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;

CREATE OR REPLACE FUNCTION public.update_supplier(p_id_supplier bigint, p_name text, p_email text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');

  SELECT pg_catalog.to_jsonb(s) INTO v_old FROM public.supplier s WHERE s.id_business = l.o_id_business AND s.id = p_id_supplier FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters; a removed supplier is not brought back', 'supplier', p_id_supplier);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND pg_catalog.lower(email) = pg_catalog.lower(p_email)
       AND NOT is_deleted AND id <> p_id_supplier) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', p_id_supplier);
  END IF;
  UPDATE public.supplier SET name = pg_catalog.btrim(p_name), email = NULLIF(p_email, ''), is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_supplier;
  v_id := p_id_supplier;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;

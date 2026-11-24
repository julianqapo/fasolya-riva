-- 0069_cloud_rules_held_by_the_tables
--
-- RUNS ON: cloud
-- WHAT:    DATABASE IS THE GATE RULE for the cloud-only tables:
--          - reservation_order_pending (trg_reservation_order_pending_guard): approved, rejected, expired and cancelled
--            are final (ORDER_NOT_PENDING); a gift wish's gifter is set only while it waits and is never replaced
--            (WISH_TAKEN).
--          - customer_chat and debt_confirmation (fn_answer_final): an answer is final (STATUS_ALREADY_CHANGED,
--            DEBT_ALREADY_ANSWERED).
--          - register_business saves the owner's email in lowercase, as business_email_lower_check (0068) requires.
-- WHY:     Example: a bug in a future "reopen order" function sets an expired app order back to waiting, and staff
--          approve food the customer was told would not come; or a second gifter overwrites the first, and both pay.
--          Now the tables refuse it.
-- MATCHES: sql/triggers/fn_reservation_order_pending_guard.sql, sql/triggers/fn_answer_final.sql,
--          sql/rpc/register_business.sql, sql/RULES.md DATABASE IS THE GATE RULE

-- triggers/fn_reservation_order_pending_guard.sql
CREATE FUNCTION public.fn_reservation_order_pending_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.status <> 'pending' AND NEW.status IS DISTINCT FROM OLD.status THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', pg_catalog.format('app order %s is %s and cannot change', NEW.id, OLD.status), 'reservation_order_pending', NEW.id);
  END IF;
  IF NEW.id_customer_gifter IS NOT NULL AND NEW.id_customer_gifter IS DISTINCT FROM OLD.id_customer_gifter
     AND (OLD.id_customer_gifter IS NOT NULL OR OLD.status <> 'pending') THEN
    PERFORM public.fn_raise('WISH_TAKEN', pg_catalog.format('wish %s was already gifted or is no longer open', NEW.id), 'reservation_order_pending', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_pending_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_pending_guard() FROM PUBLIC;
CREATE TRIGGER trg_reservation_order_pending_guard BEFORE UPDATE ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_order_pending_guard();

-- triggers/fn_answer_final.sql
CREATE FUNCTION public.fn_answer_final()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_TABLE_NAME = 'customer_chat' AND OLD.status::text <> 'requested'
     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.answered_at IS DISTINCT FROM OLD.answered_at) THEN
    PERFORM public.fn_raise('STATUS_ALREADY_CHANGED', pg_catalog.format('chat %s was already answered', NEW.id), 'customer_chat', NEW.id);
  END IF;
  IF TG_TABLE_NAME = 'debt_confirmation' AND OLD.status::text <> 'pending'
     AND (NEW.status IS DISTINCT FROM OLD.status OR NEW.answered_at IS DISTINCT FROM OLD.answered_at) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', pg_catalog.format('debt question %s was already answered', NEW.id), 'debt_confirmation', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_answer_final() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_answer_final() FROM PUBLIC;
CREATE TRIGGER trg_customer_chat_answer_final BEFORE UPDATE ON public.customer_chat
  FOR EACH ROW EXECUTE FUNCTION public.fn_answer_final();
CREATE TRIGGER trg_debt_confirmation_answer_final BEFORE UPDATE ON public.debt_confirmation
  FOR EACH ROW EXECUTE FUNCTION public.fn_answer_final();

-- rpc/register_business.sql
CREATE OR REPLACE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text,
  p_base_decimal_places integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_email text; v_ok timestamptz; v_origin text; v_type bigint; v_id bigint;
BEGIN
  IF v_uid IS NULL OR auth.jwt() ? 'id_staff' THEN PERFORM public.fn_raise('NO_PERMISSION', 'log in first', NULL, NULL); END IF;
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = v_uid;   -- lowercase, as the table requires
  IF v_email IS NULL OR v_ok IS NULL THEN PERFORM public.fn_raise('EMAIL_NOT_VERIFIED', 'confirm your email first', NULL, NULL); END IF;
  v_origin := COALESCE(NULLIF(pg_catalog.current_setting('request.headers', true), ''), '{}')::jsonb ->> 'origin';
  SELECT id INTO v_type FROM public.business_type
   WHERE name = pg_catalog.substring(COALESCE(v_origin, ''), '^https://([a-z]+)\.fasolya\.com$');
  IF v_type IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'sign up on your business type''s address', NULL, NULL); END IF;
  IF COALESCE(p_organization_slug, '') !~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'
     OR p_organization_slug IN ('login', 'logout', 'signup', 'account', 'orders', 'settings', 'help', 'offline') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a link name of 3 to 40 lowercase letters, digits and hyphens', NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE organization_slug = p_organization_slug) THEN
    PERFORM public.fn_raise('SLUG_TAKEN', 'this link name is taken', 'business', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_name, '')) = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
     OR COALESCE(p_base_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_base_symbol, '')) = '' OR p_base_decimal_places NOT BETWEEN 0 AND 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, time zone and base currency', NULL, NULL);
  END IF;
  INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, sync_type)
  VALUES (p_organization_slug, v_email, pg_catalog.btrim(p_name), v_type, p_timezone, 'cloud') RETURNING id INTO v_id;
  INSERT INTO public.currency (id_business, code, symbol, decimal_places, is_base)
  VALUES (v_id, p_base_code, p_base_symbol, p_base_decimal_places, true);
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;
ALTER FUNCTION public.register_business(text, text, text, text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_business(text, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_business(text, text, text, text, text, integer) TO authenticated;

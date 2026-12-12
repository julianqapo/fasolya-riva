-- 0289_debt_needs_customer_name
--
-- RUNS ON: cloud
-- WHAT:    A debt asked at the table is confirmed only by an account that has a name: answer_debt_request refuses with
--          NAME_REQUIRED (no more "App customer" or the nickname in its place), and the debt_request guard holds it for
--          the table: a request goes from pending to confirmed only with the customer's own name.
-- WHY:     An account made with Face ID or a fingerprint now asks nothing at all, not even a name (PASSKEY SIGN-UP RULE,
--          owner 2026-12-12: one click, the finger, in). The name is asked when it is needed: staff call about a debt by
--          name. Example: Sara made her account with one touch; at table 4 the waiter asks 40,000; her bell says "Add your
--          name", Account opens, she types "Sara Haddad", confirms, and the cashier's list says Sara Haddad, not "App customer".
-- SAFE:    Same inputs and outputs; one more refusal. No table changes; no row is touched by the migration itself. Every
--          account made before had a name (the app required it), so no customer who could confirm before is stopped.
-- MATCHES: sql/rpc/answer_debt_request.sql, sql/triggers/fn_debt_request_guard.sql; sql/RULES.md DEBT CONFIRMED FIRST RULE,
--          PASSKEY SIGN-UP RULE
-- TESTS:   sql_test/attack/63_debt_requests.sql (N37: an account with no name is refused and nothing is saved; with its
--          name added, the same answer confirms with that name; a direct write with another name is refused)

-- rpc/answer_debt_request.sql
CREATE OR REPLACE FUNCTION public.answer_debt_request(p_id_business bigint, p_id_debt_request bigint, p_confirm boolean, p_id_customer_contact bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid := public.fn_customer_login(); v_status text; v_new text; v_phone text; v_name text;
BEGIN
  IF p_confirm IS NULL OR (NOT p_confirm AND p_id_customer_contact IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'confirm with a phone, or deny', 'debt_request', p_id_debt_request);
  END IF;
  SELECT d.status INTO v_status FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request AND j.id_customer = v_me
     AND d.created_at >= public.fn_rls_customer_since()
     FOR UPDATE OF d;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'debt request not found', 'debt_request', p_id_debt_request); END IF;
  v_new := CASE WHEN p_confirm THEN 'confirmed' ELSE 'denied' END;
  IF v_status = v_new OR v_status = 'used' AND p_confirm THEN
    RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', v_new);
  ELSIF v_status IN ('confirmed', 'denied', 'used') THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ANSWERED', 'you already answered this debt', 'debt_request', p_id_debt_request);
  ELSIF v_status <> 'pending' THEN
    PERFORM public.fn_raise('DEBT_REQUEST_ENDED', 'the place took this request back, or the bill closed', 'debt_request', p_id_debt_request);
  END IF;
  IF p_confirm THEN
    SELECT NULLIF(pg_catalog.btrim(name), '') INTO v_name FROM public.customer WHERE id = v_me;
    IF v_name IS NULL THEN
      PERFORM public.fn_raise('NAME_REQUIRED', 'add your name on Account, then confirm: the place sees it with your phone', 'debt_request', p_id_debt_request);
    END IF;
    IF p_id_customer_contact IS NULL THEN
      PERFORM public.fn_raise('PHONE_REQUIRED', 'choose the phone the place may call about this debt', 'debt_request', p_id_debt_request);
    END IF;
    SELECT phone_number INTO v_phone FROM public.customer_contact WHERE id = p_id_customer_contact AND id_customer = v_me;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'phone not found', 'customer_contact', p_id_customer_contact); END IF;
    UPDATE public.debt_request SET status = 'confirmed', confirmed_at = pg_catalog.now(), name = v_name, phone_number = v_phone
     WHERE id_business = p_id_business AND id = p_id_debt_request;
  ELSE
    UPDATE public.debt_request SET status = 'denied', ended_at = pg_catalog.now()
     WHERE id_business = p_id_business AND id = p_id_debt_request;
  END IF;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', v_new);
END
$$;
ALTER FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.answer_debt_request(bigint, bigint, boolean, bigint) TO authenticated;

-- triggers/fn_debt_request_guard.sql (the trigger itself is unchanged)
CREATE OR REPLACE FUNCTION public.fn_debt_request_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'pending' OR NEW.name IS NOT NULL OR NEW.phone_number IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a debt request starts unanswered', 'debt_request', NEW.id);
    END IF;
    IF EXISTS (SELECT 1 FROM public.join_table j WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND j.is_discharged) THEN
      PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', NEW.id_join_table);
    END IF;
    IF EXISTS (SELECT 1 FROM public.join_table j JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation
                WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND r.is_discharged) THEN
      PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'join_table', NEW.id_join_table);
    END IF;
    RETURN NEW;
  END IF;
  IF (NEW.id_business, NEW.id, NEW.id_join_table, NEW.id_staff, NEW.amount, NEW.created_at)
     IS DISTINCT FROM (OLD.id_business, OLD.id, OLD.id_join_table, OLD.id_staff, OLD.amount, OLD.created_at)
     OR NEW.confirmed_at IS DISTINCT FROM OLD.confirmed_at AND NOT (OLD.status = 'pending' AND NEW.status = 'confirmed')
     OR NEW.status IS DISTINCT FROM OLD.status AND NOT (
          (OLD.status = 'pending' AND NEW.status IN ('confirmed', 'denied', 'removed', 'closed'))
       OR (OLD.status = 'confirmed' AND NEW.status IN ('used', 'removed', 'closed'))
       OR (OLD.status = 'denied' AND NEW.status = 'removed')
       OR (OLD.status IN ('removed', 'closed') AND NEW.status = 'used' AND OLD.confirmed_at IS NOT NULL))
     -- a name and a phone come only with the confirmation; afterwards they may only be erased
     OR (NEW.name IS DISTINCT FROM OLD.name AND NEW.name IS NOT NULL OR NEW.phone_number IS DISTINCT FROM OLD.phone_number AND NEW.phone_number IS NOT NULL)
        AND NOT (OLD.status = 'pending' AND NEW.status = 'confirmed') THEN
    PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('a debt request does not go from %s to %s this way', OLD.status, NEW.status), 'debt_request', OLD.id);
  END IF;
  IF OLD.status = 'pending' AND NEW.status = 'confirmed' AND NOT EXISTS (
       SELECT 1 FROM public.join_table j JOIN public.customer c ON c.id = j.id_customer
        WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table AND NULLIF(pg_catalog.btrim(c.name), '') = NEW.name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'a debt is confirmed with the customer''s own name', 'debt_request', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_debt_request_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_guard() FROM PUBLIC;

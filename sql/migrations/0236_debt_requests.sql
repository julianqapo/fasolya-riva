-- 0236_debt_requests
--
-- RUNS ON: cloud
-- WHAT:    DEBT CONFIRMED FIRST RULE, the cloud's part. The table debt_request (with its guard and its push), the cloud's
--          fn_debt_request_read, and the debt guard rewritten: a debt on a customer with the app only from the request they
--          confirmed, for this bill and amount (replaces the check that they joined the bill: a request is made only for a
--          guest at the table). Staff list the guests by nickname and the requests (list_bill_debts), ask (ask_debt) and
--          take a request back while the bill is open (remove_debt_request); a hybrid shop PC does the same for its tablets
--          (list_bill_debts_server, ask_debt_server, remove_debt_request_server) and reads a bill's requests when it closes
--          it (read_bill_debts). The customer sees the requests in the bell (list_my_debt_requests) and confirms with one of
--          their phones, or denies (answer_debt_request). A debt made from a confirmed request is recorded confirmed at once
--          (debt_confirmation, no second question and no push); closing the bill ends its requests (used, or closed with the
--          shared phone erased); deleting the account ends theirs and erases what they shared. push_outbox learns the event
--          debt_request.
-- WHY:     The bill closed before the customer agreed, and staff picking a customer saw app customers' phones (owner,
--          2026-12-05: "the phone number must be only visible when the customer accepts the debt").
-- SAFE:    A new table and new functions; the push_outbox CHECK only gains a value (added NOT VALID, then validated: every
--          saved row has an old value). The changed functions keep their inputs.
-- MATCHES: sql/tables/debt_request.sql, sql/tables/push_outbox.sql; sql/triggers/fn_debt_request_guard.sql,
--          fn_debt_request_push.sql, fn_reservation_transaction_debt_join.sql, fn_reservation_transaction_debt_confirmation.sql,
--          fn_debt_confirmation_push.sql; sql/rpc/fn_debt_request_read.sql, fn_bill_debts.sql, fn_ask_debt.sql,
--          fn_remove_debt_request.sql, list_bill_debts.sql, ask_debt.sql, remove_debt_request.sql, list_bill_debts_server.sql,
--          ask_debt_server.sql, remove_debt_request_server.sql, read_bill_debts.sql, list_my_debt_requests.sql,
--          answer_debt_request.sql, fn_discharge_join_tables.sql, delete_customer_account.sql, push_batch.sql;
--          sql/RULES.md DEBT CONFIRMED FIRST RULE
-- tables/debt_request.sql
CREATE TABLE public.debt_request (
  id            bigserial    NOT NULL,
  id_business   bigint       NOT NULL,
  id_join_table bigint       NOT NULL,
  id_staff      bigint       NOT NULL,
  amount        bigint       NOT NULL,
  status        varchar(10)  NOT NULL DEFAULT 'pending',
  name          varchar(200) NULL,
  phone_number  varchar(30)  NULL,
  created_at    timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  confirmed_at  timestamptz  NULL,
  ended_at      timestamptz  NULL,
  CONSTRAINT debt_request_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT debt_request_join_fkey FOREIGN KEY (id_business, id_join_table)
    REFERENCES public.join_table (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_request_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT debt_request_amount_check CHECK (amount > 0),
  CONSTRAINT debt_request_status_check CHECK (
       (status = 'pending' AND confirmed_at IS NULL AND ended_at IS NULL)
    OR (status = 'confirmed' AND confirmed_at IS NOT NULL AND ended_at IS NULL AND name IS NOT NULL AND phone_number IS NOT NULL)
    OR (status = 'used' AND confirmed_at IS NOT NULL AND ended_at IS NOT NULL)
    OR (status IN ('denied', 'removed', 'closed') AND ended_at IS NOT NULL))
);
CREATE UNIQUE INDEX debt_request_one_open ON public.debt_request (id_business, id_join_table) WHERE status IN ('pending', 'confirmed');
ALTER TABLE public.debt_request ENABLE ROW LEVEL SECURITY;

-- tables/push_outbox.sql: the new event
ALTER TABLE public.push_outbox DROP CONSTRAINT push_outbox_event_check;
ALTER TABLE public.push_outbox ADD CONSTRAINT push_outbox_event_check CHECK (event IN ('online_order', 'order_done', 'order_cancelled',
  'debt_question', 'debt_denied', 'paid_time_ends', 'debt_request')) NOT VALID;
ALTER TABLE public.push_outbox VALIDATE CONSTRAINT push_outbox_event_check;

-- triggers/fn_debt_request_guard.sql
CREATE FUNCTION public.fn_debt_request_guard()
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
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_debt_request_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_guard() FROM PUBLIC;

CREATE TRIGGER trg_debt_request_guard BEFORE INSERT OR UPDATE ON public.debt_request
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_request_guard();

-- triggers/fn_debt_request_push.sql
CREATE FUNCTION public.fn_debt_request_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
  SELECT NEW.id_business, 'debt_request', NEW.id::text, 'customer', j.id_customer
    FROM public.join_table j WHERE j.id_business = NEW.id_business AND j.id = NEW.id_join_table
  ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_debt_request_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_push() FROM PUBLIC;

CREATE TRIGGER trg_debt_request_push AFTER INSERT ON public.debt_request
  FOR EACH ROW EXECUTE FUNCTION public.fn_debt_request_push();

-- rpc/fn_debt_request_read.sql
CREATE FUNCTION public.fn_debt_request_read(p_id_business bigint, p_id_reservation bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  SELECT pg_catalog.jsonb_build_object('id', d.id, 'status', d.status, 'id_customer', j.id_customer, 'name', d.name,
           'phone', d.phone_number, 'amount', d.amount) INTO v
    FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request AND j.id_reservation = p_id_reservation;
  RETURN v;
END
$$;
ALTER FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_request_read(bigint, bigint, bigint) FROM PUBLIC;

-- rpc/fn_bill_debts.sql
CREATE FUNCTION public.fn_bill_debts(p_id_business bigint, p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.reservation WHERE id_business = p_id_business AND id = p_id_reservation) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('bill %s not found', p_id_reservation), 'reservation', p_id_reservation);
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'people', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_join', j.id, 'nickname', c.nickname, 'since', j.created_at)
                                                    ORDER BY j.created_at, j.id)
                          FROM public.join_table j LEFT JOIN public.customer c ON c.id = j.id_customer
                         WHERE j.id_business = p_id_business AND j.id_reservation = p_id_reservation AND NOT j.is_discharged), '[]'::jsonb),
    'requests', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'id_join', j.id, 'nickname', c.nickname,
                            'amount', d.amount, 'status', d.status,
                            'name', CASE WHEN d.status = 'confirmed' THEN d.name END,
                            'phone', CASE WHEN d.status = 'confirmed' THEN d.phone_number END,
                            'asked_at', d.created_at, 'answered_at', COALESCE(d.confirmed_at, d.ended_at)) ORDER BY d.created_at, d.id)
                          FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                          LEFT JOIN public.customer c ON c.id = j.id_customer
                         WHERE d.id_business = p_id_business AND j.id_reservation = p_id_reservation
                           AND d.status IN ('pending', 'confirmed', 'denied')), '[]'::jsonb));
END
$$;
ALTER FUNCTION public.fn_bill_debts(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_debts(bigint, bigint) FROM PUBLIC;

-- rpc/fn_ask_debt.sql
CREATE FUNCTION public.fn_ask_debt(p_id_business bigint, p_id_staff bigint, p_id_join_table bigint, p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j public.join_table%ROWTYPE; v_closed boolean; v_id bigint;
BEGIN
  IF p_amount IS NULL OR p_amount = 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'how much is the debt', 'join_table', p_id_join_table); END IF;
  IF p_amount < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a debt is more than 0', 'join_table', p_id_join_table); END IF;
  PERFORM public.fn_check_amount(p_amount, 'join_table', p_id_join_table);
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such guest at this business', 'join_table', p_id_join_table); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = j.id_reservation FOR UPDATE;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', j.id_reservation); END IF;
  SELECT * INTO j FROM public.join_table WHERE id_business = p_id_business AND id = p_id_join_table;   -- read again under the bill
  IF j.is_discharged THEN PERFORM public.fn_raise('CUSTOMER_LEFT', 'this guest left the table', 'join_table', p_id_join_table); END IF;
  IF EXISTS (SELECT 1 FROM public.debt_request WHERE id_business = p_id_business AND id_join_table = p_id_join_table
               AND status IN ('pending', 'confirmed')) THEN
    PERFORM public.fn_raise('DEBT_ALREADY_ASKED', 'this guest already has a debt asked: remove it to ask another amount', 'join_table', p_id_join_table);
  END IF;
  INSERT INTO public.debt_request (id_business, id_join_table, id_staff, amount)
  VALUES (p_id_business, p_id_join_table, p_id_staff, p_amount) RETURNING id INTO v_id;
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.fn_ask_debt(bigint, bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_ask_debt(bigint, bigint, bigint, bigint) FROM PUBLIC;

-- rpc/fn_remove_debt_request.sql
CREATE FUNCTION public.fn_remove_debt_request(p_id_business bigint, p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_bill bigint; v_closed boolean; v_status text;
BEGIN
  SELECT j.id_reservation INTO v_bill FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
   WHERE d.id_business = p_id_business AND d.id = p_id_debt_request;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no such debt request', 'debt_request', p_id_debt_request); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  SELECT status INTO v_status FROM public.debt_request WHERE id_business = p_id_business AND id = p_id_debt_request FOR UPDATE;
  IF v_status = 'removed' THEN RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', 'removed'); END IF;
  IF v_status = 'used' THEN PERFORM public.fn_raise('DEBT_ALREADY_USED', 'this debt is already on the closed bill', 'debt_request', p_id_debt_request); END IF;
  IF v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'the bill is closed', 'reservation', v_bill); END IF;
  IF v_status = 'closed' THEN PERFORM public.fn_raise('DEBT_REQUEST_ENDED', 'this request ended: the customer deleted their account', 'debt_request', p_id_debt_request); END IF;
  UPDATE public.debt_request SET status = 'removed', ended_at = pg_catalog.now(), name = NULL, phone_number = NULL
   WHERE id_business = p_id_business AND id = p_id_debt_request;
  RETURN pg_catalog.jsonb_build_object('id', p_id_debt_request, 'status', 'removed');
END
$$;
ALTER FUNCTION public.fn_remove_debt_request(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_remove_debt_request(bigint, bigint) FROM PUBLIC;

-- rpc/list_bill_debts.sql
CREATE FUNCTION public.list_bill_debts(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  RETURN public.fn_bill_debts(l.o_id_business, p_id_reservation);
END
$$;
ALTER FUNCTION public.list_bill_debts(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_debts(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_debts(bigint) TO authenticated;

-- rpc/ask_debt.sql
CREATE FUNCTION public.ask_debt(p_id_join_table bigint, p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'at the business, ask on the shop PC''s address', 'business', l.o_id_business);
  END IF;
  v := public.fn_ask_debt(l.o_id_business, l.o_id_staff, p_id_join_table, p_amount);
  PERFORM public.fn_log(l.o_id_business, 'debt_request', (v ->> 'id')::bigint, 'insert',
    pg_catalog.jsonb_build_object('id_join_table', p_id_join_table, 'amount', p_amount), l.o_id_staff, NULL);
  RETURN v;
END
$$;
ALTER FUNCTION public.ask_debt(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt(bigint, bigint) TO authenticated;

-- rpc/remove_debt_request.sql
CREATE FUNCTION public.remove_debt_request(p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('take_payment');
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) = 'hybrid' THEN
    PERFORM public.fn_raise('HYBRID_READ_ONLY', 'at the business, remove it on the shop PC''s address', 'business', l.o_id_business);
  END IF;
  v := public.fn_remove_debt_request(l.o_id_business, p_id_debt_request);
  PERFORM public.fn_log(l.o_id_business, 'debt_request', p_id_debt_request, 'update',
    pg_catalog.jsonb_build_object('status', pg_catalog.jsonb_build_object('new_value', 'removed')), l.o_id_staff, NULL);
  RETURN v;
END
$$;
ALTER FUNCTION public.remove_debt_request(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_debt_request(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_debt_request(bigint) TO authenticated;

-- rpc/list_bill_debts_server.sql
CREATE FUNCTION public.list_bill_debts_server(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  RETURN public.fn_bill_debts(v_biz, p_id_reservation);
END
$$;
ALTER FUNCTION public.list_bill_debts_server(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_debts_server(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_debts_server(bigint) TO authenticated;

-- rpc/ask_debt_server.sql
CREATE FUNCTION public.ask_debt_server(p_id_staff bigint, p_id_join_table bigint, p_amount bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s record;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  SELECT is_active, is_deleted INTO s FROM public.staff WHERE id_business = v_biz AND id = p_id_staff;
  IF NOT FOUND OR s.is_deleted THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member on the cloud yet', 'staff', p_id_staff); END IF;
  IF NOT s.is_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  RETURN public.fn_ask_debt(v_biz, p_id_staff, p_id_join_table, p_amount);
END
$$;
ALTER FUNCTION public.ask_debt_server(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_debt_server(bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_debt_server(bigint, bigint, bigint) TO authenticated;

-- rpc/remove_debt_request_server.sql
CREATE FUNCTION public.remove_debt_request_server(p_id_debt_request bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets ask the cloud with their own login', 'business', v_biz);
  END IF;
  RETURN public.fn_remove_debt_request(v_biz, p_id_debt_request);
END
$$;
ALTER FUNCTION public.remove_debt_request_server(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_debt_request_server(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_debt_request_server(bigint) TO authenticated;

-- rpc/read_bill_debts.sql
CREATE FUNCTION public.read_bill_debts(p_id_reservation bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', d.id, 'status', d.status, 'id_customer', j.id_customer,
                     'name', CASE WHEN d.status = 'confirmed' THEN d.name END, 'phone', CASE WHEN d.status = 'confirmed' THEN d.phone_number END,
                     'amount', d.amount) ORDER BY d.id)
                     FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                    WHERE d.id_business = v_biz AND j.id_reservation = p_id_reservation), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.read_bill_debts(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.read_bill_debts(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.read_bill_debts(bigint) TO authenticated;

-- rpc/list_my_debt_requests.sql
CREATE FUNCTION public.list_my_debt_requests()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid := public.fn_customer_login();
BEGIN
  RETURN COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', d.id_business, 'id', d.id, 'business', b.name,
                     'slug', b.organization_slug, 'amount', d.amount, 'currency', cu.code, 'decimals', cu.decimal_places, 'asked_at', d.created_at)
                     ORDER BY d.created_at, d.id)
                     FROM public.debt_request d JOIN public.join_table j ON j.id_business = d.id_business AND j.id = d.id_join_table
                     JOIN public.business b ON b.id = d.id_business
                     JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                    WHERE j.id_customer = v_me AND d.status = 'pending' AND d.created_at >= public.fn_rls_customer_since()), '[]'::jsonb);
END
$$;
ALTER FUNCTION public.list_my_debt_requests() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_debt_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_debt_requests() TO authenticated;

-- rpc/answer_debt_request.sql
CREATE FUNCTION public.answer_debt_request(p_id_business bigint, p_id_debt_request bigint, p_confirm boolean, p_id_customer_contact bigint DEFAULT NULL)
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
    IF p_id_customer_contact IS NULL THEN
      PERFORM public.fn_raise('PHONE_REQUIRED', 'choose the phone the place may call about this debt', 'debt_request', p_id_debt_request);
    END IF;
    SELECT phone_number INTO v_phone FROM public.customer_contact WHERE id = p_id_customer_contact AND id_customer = v_me;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'phone not found', 'customer_contact', p_id_customer_contact); END IF;
    SELECT COALESCE(NULLIF(pg_catalog.btrim(name), ''), NULLIF(pg_catalog.btrim(nickname), ''), 'App customer') INTO v_name
      FROM public.customer WHERE id = v_me;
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

-- triggers/fn_reservation_transaction_debt_join.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_debt_join()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v jsonb;
BEGIN
  SELECT id_customer INTO v_app FROM public.business_customer WHERE id_business = NEW.id_business AND id = NEW.id_business_customer;
  IF v_app IS NULL THEN
    IF NEW.id_debt_request IS NOT NULL THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'a confirmed debt goes only on the account of the customer who confirmed it', 'debt_request', NEW.id_debt_request);
    END IF;
    RETURN NEW;
  END IF;
  -- a customer with the app owes only what they confirmed (DEBT CONFIRMED FIRST RULE, 0235)
  IF NEW.id_debt_request IS NULL THEN
    PERFORM public.fn_raise('DEBT_NEEDS_CONFIRMATION', 'this customer has the app: they confirm the debt first', 'business_customer', NEW.id_business_customer);
  END IF;
  v := public.fn_debt_request_read(NEW.id_business, NEW.id_reservation, NEW.id_debt_request);
  IF v IS NULL OR (v ->> 'id_customer')::uuid IS DISTINCT FROM v_app THEN
    PERFORM public.fn_raise('NOT_FOUND', 'no such debt request for this customer on this bill', 'debt_request', NEW.id_debt_request);
  END IF;
  IF v ->> 'status' IS DISTINCT FROM 'confirmed' THEN
    PERFORM public.fn_raise('DEBT_NOT_CONFIRMED', 'the customer has not confirmed this debt', 'debt_request', NEW.id_debt_request);
  END IF;
  IF (v ->> 'amount')::bigint IS DISTINCT FROM NEW.amount
     OR NOT EXISTS (SELECT 1 FROM public.currency WHERE id_business = NEW.id_business AND id = NEW.id_currency AND is_base) THEN
    PERFORM public.fn_raise('DEBT_AMOUNT_CHANGED', 'the customer confirmed another amount', 'debt_request', NEW.id_debt_request);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_join() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_join() FROM PUBLIC;

-- triggers/fn_reservation_transaction_debt_confirmation.sql
CREATE OR REPLACE FUNCTION public.fn_reservation_transaction_debt_confirmation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_app uuid; v_ok boolean;
BEGIN
  SELECT bc.id_customer INTO v_app FROM public.business_customer bc WHERE bc.id_business = NEW.id_business AND bc.id = NEW.id_business_customer;
  IF v_app IS NOT NULL AND EXISTS (SELECT 1 FROM public.customer c WHERE c.id = v_app AND NOT c.is_deleted) THEN
    -- a debt made from a request this customer confirmed on the cloud, for this bill and this amount (DEBT CONFIRMED FIRST
    -- RULE, 0235), is already answered: recorded as confirmed, nobody is asked twice. Checked here on the cloud's own
    -- table, never taken from the pushed row: a shop PC that names a request the customer never confirmed gets the
    -- question asked as before.
    v_ok := NEW.id_debt_request IS NOT NULL AND EXISTS (SELECT 1 FROM public.debt_request d JOIN public.join_table j
              ON j.id_business = d.id_business AND j.id = d.id_join_table
             WHERE d.id_business = NEW.id_business AND d.id = NEW.id_debt_request AND d.confirmed_at IS NOT NULL
               AND d.amount = NEW.amount AND j.id_customer = v_app AND j.id_reservation = NEW.id_reservation);
    INSERT INTO public.debt_confirmation (id_business, id_reservation_transaction, id_customer, status, answered_at)
    VALUES (NEW.id_business, NEW.id, v_app, CASE WHEN v_ok THEN 'confirmed' ELSE 'pending' END, CASE WHEN v_ok THEN pg_catalog.now() END)
    ON CONFLICT (id_business, id_reservation_transaction) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_transaction_debt_confirmation() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_transaction_debt_confirmation() FROM PUBLIC;

-- triggers/fn_debt_confirmation_push.sql
CREATE OR REPLACE FUNCTION public.fn_debt_confirmation_push()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status <> 'pending' THEN
    NULL;   -- a debt the customer confirmed before it was made (0235): nothing to ask
  ELSIF TG_OP = 'INSERT' THEN
    INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer)
    VALUES (NEW.id_business, 'debt_question', NEW.id::text, 'customer', NEW.id_customer) ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  ELSE
    INSERT INTO public.push_outbox (id_business, event, ref, audience)
    VALUES (NEW.id_business, 'debt_denied', NEW.id::text, 'staff') ON CONFLICT (id_business, event, ref, audience) DO NOTHING;
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_debt_confirmation_push() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_debt_confirmation_push() FROM PUBLIC;

-- rpc/fn_discharge_join_tables.sql
CREATE OR REPLACE FUNCTION public.fn_discharge_join_tables(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE j record;
BEGIN
  -- LOCK BEFORE READ (0111): the accounts of everyone at this table first, smallest id first, before any seat or chat is
  -- touched. A scan elsewhere holds its own account while it ends its seat here and deletes its chats here; taking the
  -- accounts first makes this close wait for that scan instead of holding a chat it needs (a deadlock, 40P01).
  PERFORM 1 FROM public.customer c WHERE c.id IN (SELECT j2.id_customer FROM public.join_table j2
     WHERE j2.id_business = p_id_business AND j2.id_reservation = p_id_reservation AND NOT j2.is_discharged)
   ORDER BY c.id FOR UPDATE;
  FOR j IN SELECT id FROM public.join_table WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(p_id_business, j.id);
  END LOOP;
  -- wishes this bill gifted, not approved yet: open again for someone else. One already on this bill (approved on the shop
  -- PC, the cloud not told yet) keeps its gifter, and the step below marks it approved (GIFT WISH RULE, 0110)
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation_gifter = p_id_reservation AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
  -- wishes of this bill (the wisher left): expired, gifter cleared. One already on the gifter's bill is left pending with its
  -- gifter: the gifter's table pays for it, and it is approved when that bill closes (0110)
  UPDATE public.reservation_order_pending p SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_business = p_id_business AND p.id_reservation = p_id_reservation AND p.is_gift_wish AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);
  -- app orders already on this bill (approved locally, the cloud never heard it): approved
  UPDATE public.reservation_order_pending p SET status = 'approved', id_staff_approved = ro.id_staff, approved_at = ro.created_at, updated_at = pg_catalog.now()
    FROM public.reservation_order ro
   WHERE p.id_business = p_id_business AND p.status = 'pending' AND ro.id_business = p.id_business
     AND ro.id_reservation_order_pending = p.id AND ro.id_reservation = p_id_reservation AND ro.id_staff IS NOT NULL
     AND NOT ro.is_deleted;
  -- app orders still waiting on this bill and never put on it: expired ("Not served: the bill was closed first")
  UPDATE public.reservation_order_pending SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND status = 'pending' AND NOT is_gift_wish;
  -- DEBT CONFIRMED FIRST RULE (0235): the bill's debt requests end. The one its debt was made from is 'used' (also one staff
  -- had removed or that closed meanwhile, when a hybrid shop PC closed the bill with it before the cloud heard: the customer
  -- confirmed it); the others are 'closed', and a phone shared for a debt that was never made is erased
  UPDATE public.debt_request d SET status = 'used', ended_at = COALESCE(d.ended_at, pg_catalog.now())
    FROM public.join_table jt
   WHERE d.id_business = p_id_business AND jt.id_business = d.id_business AND jt.id = d.id_join_table AND jt.id_reservation = p_id_reservation
     AND d.status IN ('confirmed', 'removed', 'closed') AND d.confirmed_at IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.reservation_transaction rt WHERE rt.id_business = d.id_business AND rt.id_debt_request = d.id);
  UPDATE public.debt_request d SET status = 'closed', ended_at = pg_catalog.now(), name = NULL, phone_number = NULL
    FROM public.join_table jt
   WHERE d.id_business = p_id_business AND jt.id_business = d.id_business AND jt.id = d.id_join_table AND jt.id_reservation = p_id_reservation
     AND d.status IN ('pending', 'confirmed');
END
$$;
ALTER FUNCTION public.fn_discharge_join_tables(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_discharge_join_tables(bigint, bigint) FROM PUBLIC;

-- rpc/delete_customer_account.sql
CREATE OR REPLACE FUNCTION public.delete_customer_account()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_j record;
BEGIN
  v_me := public.fn_customer_login();

  PERFORM 1 FROM public.customer WHERE id = v_me AND NOT is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  -- FINISHED ORDER (0102): its step is finished AND its bill is closed. Why: staff mark a delivery delivered before the
  -- cashier closes the bill; deleting in between erased the phone and address of a customer who still owed it.
  IF EXISTS (SELECT 1 FROM public.customer_order_tracking t WHERE t.id_customer = v_me
               AND (t.status IS NULL OR t.status NOT IN ('delivered', 'picked_up', 'cancelled')
                    OR EXISTS (SELECT 1 FROM public.reservation r WHERE r.id_business = t.id_business AND r.id = t.id_reservation
                                 AND NOT r.is_discharged))) THEN
    PERFORM public.fn_raise('ORDER_ACTIVE', 'You have an order in progress. You can delete your account once it is finished.', NULL, NULL);
  END IF;
  FOR v_j IN SELECT id_business, id FROM public.join_table WHERE id_customer = v_me AND NOT is_discharged LOOP
    PERFORM public.fn_discharge_join_row(v_j.id_business, v_j.id);
  END LOOP;
  -- DEBT CONFIRMED FIRST RULE (0235): a debt asked and not made yet is never made now (nobody could be called about it), and
  -- the name and phone they shared are erased; a debt already made keeps its row on the business's books
  UPDATE public.debt_request d SET status = CASE WHEN d.status IN ('pending', 'confirmed') THEN 'closed' ELSE d.status END,
         ended_at = COALESCE(d.ended_at, pg_catalog.now()), name = NULL, phone_number = NULL
    FROM public.join_table j
   WHERE j.id_business = d.id_business AND j.id = d.id_join_table AND j.id_customer = v_me
     AND (d.status IN ('pending', 'confirmed') OR d.name IS NOT NULL OR d.phone_number IS NOT NULL);
  UPDATE public.reservation_order_pending SET status = 'cancelled', updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NULL;
  -- a wish someone already gifted expires too: a deleted account receives nothing, and the gifter is not charged
  UPDATE public.reservation_order_pending SET status = 'expired', id_reservation_gifter = NULL, id_customer_gifter = NULL,
         updated_at = pg_catalog.now()
   WHERE id_customer = v_me AND status = 'pending' AND id_customer_gifter IS NOT NULL;
  -- GIFT WISH RULE (0108): a gift they made, not on a bill yet, goes back to open. One already on a bill (approved on the
  -- shop PC, the cloud not told yet) keeps its gifter, as in fn_discharge_join_row (0103): cleared, someone else could gift
  -- it again while the gifter's table pays for it.
  UPDATE public.reservation_order_pending p SET id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
   WHERE p.id_customer_gifter = v_me AND p.status = 'pending'
     AND NOT EXISTS (SELECT 1 FROM public.reservation_order ro WHERE ro.id_business = p.id_business AND ro.id_reservation_order_pending = p.id
                        AND NOT ro.is_deleted);   -- 0219: a line taken off is on no bill
  UPDATE public.reservation_order_pending SET delivery_phone = '[erased]', delivery_address = '[erased]'
   WHERE id_customer = v_me AND (delivery_phone IS NOT NULL OR delivery_address IS NOT NULL);
  DELETE FROM public.customer_contact WHERE id_customer = v_me;
  DELETE FROM public.customer_location WHERE id_customer = v_me;
  DELETE FROM public.customer_favourite_business WHERE id_customer = v_me;   -- BUSINESS DIRECTORY RULE (0119)
  DELETE FROM public.customer_block WHERE v_me IN (id_customer_blocker, id_customer_blocked);
  DELETE FROM public.customer_push_subscription WHERE id_customer = v_me;
  UPDATE public.customer SET name = NULL, email = NULL, nickname = NULL, photo_choice = 'none', photo_path = NULL,
         is_deleted = true, deleted_at = pg_catalog.now()
   WHERE id = v_me;
  -- ONE LOGIN TWO APPS RULE (0080): the same login may own a business (business.email is kept in lowercase); keep it then
  RETURN pg_catalog.jsonb_build_object('deleted', true, 'delete_login', NOT EXISTS (
    SELECT 1 FROM public.business WHERE email = pg_catalog.lower(auth.jwt() ->> 'email')));
END
$$;
ALTER FUNCTION public.delete_customer_account() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_customer_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_customer_account() TO authenticated;

-- rpc/push_batch.sql
CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 100 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a batch holds 1 to 100', NULL, NULL); END IF;
  WITH taken AS (
    UPDATE public.push_outbox o SET claimed_at = pg_catalog.now()
      FROM (SELECT id_business, id FROM public.push_outbox
             WHERE sent_at IS NULL AND created_at > pg_catalog.now() - interval '1 day'
               AND (claimed_at IS NULL OR claimed_at < pg_catalog.now() - interval '2 minutes')
             ORDER BY created_at LIMIT p_limit FOR UPDATE SKIP LOCKED) w
     WHERE o.id_business = w.id_business AND o.id = w.id
    RETURNING o.*)
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id_business', t.id_business, 'id', t.id, 'event', t.event, 'audience', t.audience,
      'data', pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object('business', b.name) || CASE t.event
        WHEN 'online_order' THEN (SELECT pg_catalog.jsonb_build_object('order_type', p.order_type, 'lines', COUNT(*) OVER ())
                                    FROM public.reservation_order_pending p WHERE p.id_business = t.id_business AND p.order_group::text = t.ref LIMIT 1)
        WHEN 'order_done' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'order_cancelled' THEN (SELECT pg_catalog.jsonb_build_object('bill', c.id_reservation, 'order_type', c.order_type, 'reason', s.cancel_reason)
                                  FROM public.order_status s JOIN public.customer_order_tracking c ON c.id_business = s.id_business AND c.id = s.id_customer_order_tracking
                                 WHERE s.id_business = t.id_business AND s.id::text = t.ref)
        WHEN 'debt_question' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation, 'amount', rt.amount, 'currency', cu.code, 'decimals', cu.decimal_places)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                  JOIN public.currency cu ON cu.id_business = rt.id_business AND cu.id = rt.id_currency
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_request' THEN (SELECT pg_catalog.jsonb_build_object('amount', d.amount, 'currency', cu.code, 'decimals', cu.decimal_places)
                                  FROM public.debt_request d JOIN public.currency cu ON cu.id_business = d.id_business AND cu.is_base
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        WHEN 'debt_denied' THEN (SELECT pg_catalog.jsonb_build_object('bill', rt.id_reservation)
                                  FROM public.debt_confirmation d JOIN public.reservation_transaction rt ON rt.id_business = d.id_business AND rt.id = d.id_reservation_transaction
                                 WHERE d.id_business = t.id_business AND d.id::text = t.ref)
        ELSE pg_catalog.jsonb_build_object('days', pg_catalog.split_part(t.ref, '/', 2)::integer)
      END),
      'devices', COALESCE(CASE WHEN t.audience = 'customer' THEN
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', cs.endpoint, 'p256dh', cs.p256dh, 'auth', cs.auth_secret, 'language', cs.language))
             FROM public.customer_push_subscription cs WHERE cs.id_customer = t.id_customer)
        ELSE
          (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('endpoint', ss.endpoint, 'p256dh', ss.p256dh, 'auth', ss.auth_secret, 'language', ss.language))
             FROM public.staff_push_subscription ss JOIN public.staff st ON st.id_business = ss.id_business AND st.id = ss.id_staff
            WHERE ss.id_business = t.id_business AND st.is_active AND NOT st.is_deleted
              AND (st.is_admin OR (t.audience = 'staff' AND CASE t.event
                    WHEN 'debt_denied' THEN public.fn_has_permission(st.id_business, st.id, 'take_payment')
                      OR public.fn_has_permission(st.id_business, st.id, 'manage_customers') OR public.fn_has_permission(st.id_business, st.id, 'corrections')
                    ELSE public.fn_has_permission(st.id_business, st.id, 'online_orders') END)))
        END, '[]'::jsonb)) ORDER BY t.created_at), '[]'::jsonb)
    INTO v
    FROM taken t JOIN public.business b ON b.id = t.id_business;
  RETURN v;
END
$$;
ALTER FUNCTION public.push_batch(integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.push_batch(integer) FROM PUBLIC;


-- 0184_hybrid_push_and_bill_requests
--
-- RUNS ON: cloud
-- WHAT:    Two things a hybrid shop's tablets could not get, because they talk only to the shop PC:
--          - push: save_push_subscription_server and remove_push_subscription_server, for the business's active shop PC,
--            which checked the tablet's own login and names that staff member;
--          - "Ask for the bill": join_table gets bill_requested_at and bill_request_sent_at (with one CHECK, NOT VALID: SAFE
--            CONSTRAINT RULE; every existing row has both NULL); ask_for_bill also keeps the ask on the customer's seat;
--            the shop PC reads the asks it has not taken (list_bill_requests) and marks them taken (mark_bill_requests_sent).
-- WHY:     A tablet working on the shop PC's address could not turn notifications on (the PC answered "cloud only"), so it
--          rang for no online order with its screen off. And a customer's "Ask for the bill" was saved on the cloud copy of
--          the bill only, which the shop's next sync puts back: the waiter's Floor never showed "Wants bill". Example: Sara
--          at Riva's table 3 taps "Ask for the bill"; the shop PC marks bill #412 and the table lights on every tablet.
-- MATCHES: sql/tables/join_table.sql, sql/rpc/ask_for_bill.sql, sql/rpc/list_bill_requests.sql,
--          sql/rpc/mark_bill_requests_sent.sql, sql/rpc/save_push_subscription_server.sql,
--          sql/rpc/remove_push_subscription_server.sql; pending-issues.md (the "wants bill" entry, removed)
ALTER TABLE public.join_table
  ADD COLUMN bill_requested_at    timestamptz NULL,
  ADD COLUMN bill_request_sent_at timestamptz NULL;
ALTER TABLE public.join_table ADD CONSTRAINT join_table_bill_request_check
  CHECK (bill_request_sent_at IS NULL OR (bill_requested_at IS NOT NULL AND bill_request_sent_at <= bill_requested_at)) NOT VALID;

CREATE OR REPLACE FUNCTION public.ask_for_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_bill bigint; v_closed boolean; v_at timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  SELECT id_reservation INTO v_bill FROM public.join_table
   WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged FOR UPDATE;
  IF v_bill IS NULL THEN PERFORM public.fn_raise('NOT_SEATED', 'you are not seated at a table of this business', 'join_table', NULL); END IF;
  SELECT is_discharged INTO v_closed FROM public.reservation WHERE id_business = p_id_business AND id = v_bill FOR UPDATE;
  IF NOT FOUND OR v_closed THEN PERFORM public.fn_raise('BILL_CLOSED', 'this bill is closed', 'reservation', v_bill); END IF;
  -- the SYNC LOCK GUARD lets this one field through for this transaction only (fn_mirror_guard)
  PERFORM pg_catalog.set_config('app.bill_request', 'on', true);
  UPDATE public.reservation SET bill_requested_at = COALESCE(bill_requested_at, pg_catalog.now())
   WHERE id_business = p_id_business AND id = v_bill
  RETURNING bill_requested_at INTO v_at;
  PERFORM pg_catalog.set_config('app.bill_request', '', true);
  -- the seat keeps this ask too (0184): the shop PC of a hybrid business takes it from here
  UPDATE public.join_table SET bill_requested_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_customer = v_me AND NOT is_discharged;
  RETURN pg_catalog.jsonb_build_object('id', v_bill, 'bill_requested_at', v_at);
END
$$;
ALTER FUNCTION public.ask_for_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.ask_for_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.ask_for_bill(bigint) TO authenticated;

CREATE FUNCTION public.list_bill_requests()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v jsonb;
BEGIN
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', x.id, 'id_reservation', x.id_reservation,
           'requested_at', x.bill_requested_at) ORDER BY x.bill_requested_at, x.id), '[]'::jsonb) INTO v
    FROM (SELECT j.id, j.id_reservation, j.bill_requested_at FROM public.join_table j
           WHERE j.id_business = v_biz AND NOT j.is_discharged AND j.bill_requested_at IS NOT NULL
             AND (j.bill_request_sent_at IS NULL OR j.bill_request_sent_at < j.bill_requested_at)
           ORDER BY j.bill_requested_at, j.id LIMIT 200) x;
  RETURN v;
END
$$;
ALTER FUNCTION public.list_bill_requests() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_requests() TO authenticated;

CREATE FUNCTION public.mark_bill_requests_sent(p_items jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) > 200
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
                 WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(pg_catalog.jsonb_typeof(e -> 'id'), '') <> 'number'
                    OR COALESCE(pg_catalog.jsonb_typeof(e -> 'requested_at'), '') <> 'string'
                    OR (e ->> 'id') !~ '^[0-9]{1,18}$' OR (e ->> 'requested_at') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9:.+-]+(Z)?$') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a list of {id, requested_at}, at most 200', 'join_table', NULL);
  END IF;
  UPDATE public.join_table j SET bill_request_sent_at = j.bill_requested_at
    FROM pg_catalog.jsonb_array_elements(p_items) e
   WHERE j.id_business = v_biz AND j.id = (e ->> 'id')::bigint AND j.bill_requested_at = (e ->> 'requested_at')::timestamptz;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('marked', v_n);
END
$$;
ALTER FUNCTION public.mark_bill_requests_sent(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.mark_bill_requests_sent(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_bill_requests_sent(jsonb) TO authenticated;

CREATE FUNCTION public.save_push_subscription_server(p_id_staff bigint, p_endpoint text, p_p256dh text, p_auth_secret text, p_language text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); s record;
BEGIN
  IF (SELECT sync_type FROM public.business WHERE id = v_biz) <> 'hybrid' THEN
    PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'a cloud business''s tablets turn push on with their own cloud login', 'business', v_biz);
  END IF;
  IF COALESCE(p_endpoint, '') = '' OR COALESCE(p_p256dh, '') = '' OR COALESCE(p_auth_secret, '') = '' OR p_language IS NULL
     OR p_language NOT IN ('en', 'ar', 'syr', 'ku')
     -- INPUT SIZE RULE (0083): the table refuses it too; a real push address is a few hundred characters
     OR pg_catalog.char_length(p_endpoint) > 2000 OR pg_catalog.char_length(p_p256dh) > 200 OR pg_catalog.char_length(p_auth_secret) > 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the push subscription is incomplete', NULL, NULL);
  END IF;
  SELECT is_active, is_deleted INTO s FROM public.staff WHERE id_business = v_biz AND id = p_id_staff;
  IF NOT FOUND OR s.is_deleted THEN PERFORM public.fn_raise('NOT_FOUND', 'no such staff member', 'staff', p_id_staff); END IF;
  IF NOT s.is_active THEN PERFORM public.fn_raise('STAFF_INACTIVE', 'this staff member is switched off', 'staff', p_id_staff); END IF;
  DELETE FROM public.customer_push_subscription WHERE endpoint = p_endpoint;
  INSERT INTO public.staff_push_subscription (id_business, id_staff, endpoint, p256dh, auth_secret, language)
  VALUES (v_biz, p_id_staff, p_endpoint, p_p256dh, p_auth_secret, p_language)
  ON CONFLICT (endpoint) DO UPDATE SET id_business = EXCLUDED.id_business, id_staff = EXCLUDED.id_staff, p256dh = EXCLUDED.p256dh,
    auth_secret = EXCLUDED.auth_secret, language = EXCLUDED.language;
  RETURN pg_catalog.jsonb_build_object('saved', true);
END
$$;
ALTER FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_push_subscription_server(bigint, text, text, text, text) TO authenticated;

CREATE FUNCTION public.remove_push_subscription_server(p_id_staff bigint, p_endpoint text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := public.fn_server_login(); v_n integer;
BEGIN
  DELETE FROM public.staff_push_subscription WHERE endpoint = p_endpoint AND id_business = v_biz AND id_staff = p_id_staff;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('removed', v_n > 0);
END
$$;
ALTER FUNCTION public.remove_push_subscription_server(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_push_subscription_server(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_push_subscription_server(bigint, text) TO authenticated;

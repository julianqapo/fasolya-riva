-- 0007_helper_functions
--
-- RUNS ON: both
-- WHAT:    Creates the internal helper functions every other function and trigger uses: raising a
--          coded error, the business lock and its checks, the staff and customer login steps,
--          today's date for a business, money conversion, the rate lookup, discounts, the change
--          log, the request key, a bill's open debt, and the developer's error log. All owned by
--          fasolya_api, none granted to logins.
-- WHY:     One copy of each rule, so no function can do it differently (e.g. round money another
--          way, or forget the permission check).
-- MATCHES: sql/rpc/<name>.sql for each function below.

-- rpc/fn_raise.sql
CREATE FUNCTION public.fn_raise(p_code text, p_message text, p_table text, p_id bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION USING
    MESSAGE = p_message,
    ERRCODE = 'check_violation',
    DETAIL  = pg_catalog.json_build_object('code', p_code, 'table', p_table, 'id', p_id)::text;
END
$$;
ALTER FUNCTION public.fn_raise(text, text, text, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_raise(text, text, text, bigint) FROM PUBLIC;

-- rpc/fn_block_on_lockdown.sql
CREATE FUNCTION public.fn_block_on_lockdown(p_id_business bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_closed  timestamptz;
  v_type    public.sync_type;
  v_sync    public.business_sync%ROWTYPE;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(p_id_business);
  SELECT closed_at, sync_type INTO v_closed, v_type FROM public.business WHERE id = p_id_business;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', p_id_business), 'business', p_id_business);
  END IF;
  IF v_closed IS NOT NULL THEN
    PERFORM public.fn_raise('BUSINESS_CLOSED', pg_catalog.format('business %s is closed', p_id_business), 'business', p_id_business);
  END IF;
  IF pg_catalog.current_setting('app.origin', true) = 'local' THEN
    SELECT * INTO v_sync FROM public.business_sync WHERE id_business = p_id_business;
    IF v_sync.is_replaced THEN
      PERFORM public.fn_raise('SERVER_REPLACED',
        pg_catalog.format('this server was replaced for business %s', p_id_business), 'business_sync', p_id_business);
    END IF;
    IF v_sync.is_lockdown_mode OR v_type = 'cloud' THEN
      PERFORM public.fn_raise('SYNC_LOCKDOWN',
        pg_catalog.format('business %s is switching to cloud, or has switched', p_id_business), 'business_sync', p_id_business);
    END IF;
  END IF;
END
$$;
ALTER FUNCTION public.fn_block_on_lockdown(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_block_on_lockdown(bigint) FROM PUBLIC;

-- rpc/fn_staff_login.sql
CREATE FUNCTION public.fn_staff_login(p_permission text, p_owner_only boolean DEFAULT false,
  OUT o_id_business bigint, OUT o_id_staff bigint, OUT o_is_admin boolean)
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_active boolean;
  v_deleted boolean;
BEGIN
  o_id_business := NULLIF(v_claims ->> 'id_business', '')::bigint;
  o_id_staff    := NULLIF(v_claims ->> 'id_staff', '')::bigint;
  IF o_id_business IS NULL OR o_id_staff IS NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a staff login', NULL, NULL);
  END IF;
  PERFORM public.fn_block_on_lockdown(o_id_business);
  SELECT is_admin, is_active, is_deleted INTO o_is_admin, v_active, v_deleted
    FROM public.staff WHERE id_business = o_id_business AND id = o_id_staff FOR SHARE;
  IF NOT FOUND OR NOT v_active OR v_deleted THEN
    PERFORM public.fn_raise('STAFF_INACTIVE', pg_catalog.format('staff %s.%s is not active', o_id_business, o_id_staff), 'staff', o_id_staff);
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

-- rpc/fn_customer_login.sql
CREATE FUNCTION public.fn_customer_login()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt();
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR v_claims ? 'id_staff' OR v_claims ? 'login_kind' THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not a customer login', NULL, NULL);
  END IF;
  RETURN v_uid;
END
$$;
ALTER FUNCTION public.fn_customer_login() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_login() FROM PUBLIC;

-- rpc/fn_business_today.sql
CREATE FUNCTION public.fn_business_today(p_id_business bigint)
RETURNS date
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (pg_catalog.now() AT TIME ZONE b.timezone)::date FROM public.business b WHERE b.id = p_id_business
$$;
ALTER FUNCTION public.fn_business_today(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_today(bigint) FROM PUBLIC;

-- rpc/fn_to_base.sql
CREATE FUNCTION public.fn_to_base(p_amount bigint, p_rate numeric, p_from_dec integer, p_to_dec integer)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount::numeric * p_rate
           * pg_catalog.power(10::numeric, (p_to_dec - p_from_dec)::numeric))::bigint
$$;
ALTER FUNCTION public.fn_to_base(bigint, numeric, integer, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_to_base(bigint, numeric, integer, integer) FROM PUBLIC;

-- rpc/fn_from_base.sql
CREATE FUNCTION public.fn_from_base(p_amount_base bigint, p_rate numeric, p_base_dec integer, p_to_dec integer)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.round(p_amount_base::numeric / p_rate
           * pg_catalog.power(10::numeric, (p_to_dec - p_base_dec)::numeric))::bigint
$$;
ALTER FUNCTION public.fn_from_base(bigint, numeric, integer, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_from_base(bigint, numeric, integer, integer) FROM PUBLIC;

-- rpc/fn_current_rate.sql
CREATE FUNCTION public.fn_current_rate(p_id_business bigint, p_id_currency bigint)
RETURNS numeric
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_is_base boolean;
  v_base    bigint;
  v_rate    numeric;
BEGIN
  SELECT is_base INTO v_is_base FROM public.currency WHERE id_business = p_id_business AND id = p_id_currency;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s.%s not found', p_id_business, p_id_currency), 'currency', p_id_currency);
  END IF;
  IF v_is_base THEN
    RETURN 1;
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = p_id_business AND is_base;
  SELECT rate INTO v_rate FROM public.exchange_rate
   WHERE id_business = p_id_business AND id_currency_from = p_id_currency AND id_currency_to = v_base
   FOR SHARE;
  IF v_rate IS NULL THEN
    PERFORM public.fn_raise('RATE_MISSING', pg_catalog.format('no exchange rate set for currency %s', p_id_currency), 'currency', p_id_currency);
  END IF;
  RETURN v_rate;
END
$$;
ALTER FUNCTION public.fn_current_rate(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_current_rate(bigint, bigint) FROM PUBLIC;

-- rpc/discount_applied.sql
CREATE FUNCTION public.discount_applied(p_total bigint, p_type public.discount_type, p_value bigint)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_type IS NULL THEN p_total
    WHEN p_type = 'amount' THEN GREATEST(0, p_total - p_value)
    ELSE p_total - pg_catalog.round(p_total::numeric * p_value / 100)::bigint
  END
$$;
ALTER FUNCTION public.discount_applied(bigint, public.discount_type, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.discount_applied(bigint, public.discount_type, bigint) FROM PUBLIC;

-- rpc/fn_log.sql
CREATE FUNCTION public.fn_log(p_id_business bigint, p_table text, p_record_id bigint,
  p_action public.log_action, p_details jsonb, p_id_staff bigint, p_id_customer uuid)
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  INSERT INTO public.log (id_business, table_name, record_id, action, details, id_staff, id_customer)
  VALUES (p_id_business, p_table, p_record_id, p_action, COALESCE(p_details, '{}'::jsonb), p_id_staff, p_id_customer)
$$;
ALTER FUNCTION public.fn_log(bigint, text, bigint, public.log_action, jsonb, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_log(bigint, text, bigint, public.log_action, jsonb, bigint, uuid) FROM PUBLIC;

-- rpc/fn_request_key_begin.sql
CREATE FUNCTION public.fn_request_key_begin(p_id_business bigint, p_request_key uuid, p_function text, p_inputs jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_hash text := pg_catalog.md5(COALESCE(p_inputs, '{}'::jsonb)::text);
  v_row  public.request_key%ROWTYPE;
BEGIN
  IF p_request_key IS NULL THEN
    PERFORM public.fn_raise('REQUEST_KEY_MISSING', 'a request key is required', NULL, NULL);
  END IF;
  INSERT INTO public.request_key (id_business, request_key, function_name, inputs_hash)
  VALUES (p_id_business, p_request_key, p_function, v_hash)
  ON CONFLICT (id_business, request_key) DO NOTHING;
  IF FOUND THEN
    RETURN NULL;
  END IF;
  SELECT * INTO v_row FROM public.request_key WHERE id_business = p_id_business AND request_key = p_request_key;
  IF v_row.function_name <> p_function OR v_row.inputs_hash <> v_hash THEN
    PERFORM public.fn_raise('REQUEST_KEY_REUSED', 'this request key was already used for another action', 'request_key', v_row.id);
  END IF;
  RETURN COALESCE(v_row.result, 'null'::jsonb);
END
$$;
ALTER FUNCTION public.fn_request_key_begin(bigint, uuid, text, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_request_key_begin(bigint, uuid, text, jsonb) FROM PUBLIC;

-- rpc/fn_request_key_finish.sql
CREATE FUNCTION public.fn_request_key_finish(p_id_business bigint, p_request_key uuid, p_result jsonb)
RETURNS jsonb
LANGUAGE sql
SET search_path = ''
AS $$
  UPDATE public.request_key SET result = COALESCE(p_result, 'null'::jsonb)
   WHERE id_business = p_id_business AND request_key = p_request_key;
  SELECT p_result;
$$;
ALTER FUNCTION public.fn_request_key_finish(bigint, uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_request_key_finish(bigint, uuid, jsonb) FROM PUBLIC;

-- rpc/fn_bill_open_debt.sql
CREATE FUNCTION public.fn_bill_open_debt(p_id_business bigint, p_id_reservation bigint, p_id_business_customer bigint)
RETURNS bigint
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(SUM(CASE WHEN type = 'debt' THEN amount_in_base_currency
                           ELSE -amount_in_base_currency END), 0)::bigint
    FROM public.reservation_transaction
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation
     AND id_business_customer = p_id_business_customer
     AND type IN ('debt', 'debt_payment', 'debt_write_off')
$$;
ALTER FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_bill_open_debt(bigint, bigint, bigint) FROM PUBLIC;

-- rpc/log_system_error.sql
CREATE FUNCTION public.log_system_error(p_id_business bigint, p_source public.error_source, p_code text,
  p_message text, p_details jsonb, p_severity public.error_severity, p_table text DEFAULT NULL,
  p_record_id bigint DEFAULT NULL, p_id_staff bigint DEFAULT NULL, p_id_customer uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_origin  text := COALESCE(NULLIF(pg_catalog.current_setting('app.origin', true), ''), 'cloud');
  v_counter bigint;
BEGIN
  PERFORM pg_catalog.pg_advisory_xact_lock(2, p_id_business::integer);
  SELECT COALESCE(MAX(counter), 0) + 1 INTO v_counter
    FROM public.system_error_log WHERE origin = v_origin AND id_business = p_id_business;
  INSERT INTO public.system_error_log (origin, id_business, table_name, record_id, id_staff, id_customer,
    error_source, error_code, error_message, error_details, severity, counter)
  VALUES (v_origin, p_id_business, p_table, p_record_id, p_id_staff, p_id_customer,
    p_source, p_code, p_message, COALESCE(p_details, '{}'::jsonb), p_severity, v_counter);
END
$$;
ALTER FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text, bigint, bigint, uuid) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.log_system_error(bigint, public.error_source, text, text, jsonb, public.error_severity, text, bigint, bigint, uuid) FROM PUBLIC;

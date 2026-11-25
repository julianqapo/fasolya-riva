-- 0114_subscriptions
--
-- RUNS ON: cloud
-- WHAT:    SUBSCRIPTION RULE, the cloud part:
--          - role fasolya_billing (NOLOGIN): the billing Edge Function's database role; it may only call
--            record_subscription_payment;
--          - table subscription_plan (read only; one plan 'regular', its price a PLACEHOLDER until the owner gives it,
--            pending-issues.md) and table business_subscription (one row per month: the free month, then one per payment;
--            append-only), with the triggers that set each month's dates and copy the end to business.subscribed_until,
--            and the guard that keeps that copy true;
--          - record_subscription_payment: one confirmed payment = one month;
--          - register_business gives every new business its free month; every business that already exists gets one now;
--          - the cloud-only tables refuse new rows of an unpaid business: reservation_order_pending (online orders and gift
--            wishes), join_table (joining a table), customer_chat (chat requests);
--          - apply_sync_batch refuses an unpaid business's sync push (the rows wait in the shop's sync_queue);
--            approve_online_order_cloud refuses to approve; get_business tells the customer app whether it takes orders.
-- WHY:     Owner's decision, 2026-11-25. Example: Adam's café (cloud mode) did not pay after its free month: the customer
--          app shows "not taking orders right now", staff can finish and close the bills already open, but open no new
--          one. Riva's restaurant (hybrid) did not pay: her shop PC works fully, but nothing reaches the cloud until she
--          pays; then the whole queue is sent in order.
-- MATCHES: sql/tables/subscription_plan.sql, sql/tables/business_subscription.sql, sql/tables/business.sql (guard triggers),
--          sql/triggers/fn_business_subscription_period.sql, fn_business_subscription_apply.sql,
--          fn_business_subscribed_until_guard.sql, fn_require_subscription_row.sql (cloud-only attachments),
--          fn_raise_immutable.sql (attachment), sql/rpc/record_subscription_payment.sql, register_business.sql,
--          apply_sync_batch.sql, approve_online_order_cloud.sql, get_business.sql; sql/RULES.md SUBSCRIPTION RULE

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_billing') THEN
    CREATE ROLE fasolya_billing NOLOGIN;
  END IF;
END $$;
GRANT USAGE ON SCHEMA public TO fasolya_billing;
-- the migration login may act as it (as for fasolya_login, 0061), so the tests can call the function the way the Edge
-- Function does. Logins (authenticated, anon) get nothing from this.
GRANT fasolya_billing TO CURRENT_USER;

-- tables/subscription_plan.sql
CREATE TABLE public.subscription_plan (
  id            bigserial   NOT NULL,
  name          varchar(40) NOT NULL,
  fee           bigint      NOT NULL,
  currency_code char(3)     NOT NULL,
  is_default    boolean     NOT NULL DEFAULT false,
  created_at    timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT subscription_plan_pkey PRIMARY KEY (id),
  CONSTRAINT subscription_plan_name_key UNIQUE (name),
  CONSTRAINT subscription_plan_fee_check CHECK (fee > 0),
  CONSTRAINT subscription_plan_currency_check CHECK (currency_code ~ '^[A-Z]{3}$'),
  CONSTRAINT subscription_plan_name_check CHECK (name ~ '^[a-z][a-z0-9_]{1,39}$')
);
CREATE UNIQUE INDEX subscription_plan_one_default ON public.subscription_plan (is_default) WHERE is_default;
ALTER TABLE public.subscription_plan ENABLE ROW LEVEL SECURITY;
CREATE POLICY subscription_plan_read ON public.subscription_plan FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.subscription_plan TO authenticated;

-- PLACEHOLDER price (pending-issues.md: Subscription price): replace with the owner's real monthly fee by a new migration
-- before the first business pays.
INSERT INTO public.subscription_plan (name, fee, currency_code, is_default) VALUES ('regular', 25000, 'IQD', true);

-- tables/business_subscription.sql
CREATE TABLE public.business_subscription (
  id                    bigserial    NOT NULL,
  id_business           bigint       NOT NULL,
  id_subscription_plan  bigint       NOT NULL,
  fee                   bigint       NOT NULL,
  currency_code         char(3)      NOT NULL,
  payment_ref           varchar(255) NULL,
  starts_at             timestamptz  NOT NULL,
  expire_at             timestamptz  NOT NULL,
  created_at            timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_subscription_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_subscription_id_key UNIQUE (id),
  CONSTRAINT business_subscription_payment_ref_key UNIQUE (payment_ref),
  CONSTRAINT business_subscription_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_subscription_plan_fkey FOREIGN KEY (id_subscription_plan)
    REFERENCES public.subscription_plan (id) ON DELETE RESTRICT,
  CONSTRAINT business_subscription_free_check CHECK ((payment_ref IS NULL) = (fee = 0)),
  CONSTRAINT business_subscription_fee_check CHECK (fee >= 0),
  CONSTRAINT business_subscription_currency_check CHECK (currency_code ~ '^[A-Z]{3}$'),
  CONSTRAINT business_subscription_ref_check CHECK (payment_ref IS NULL OR pg_catalog.btrim(payment_ref) <> ''),
  CONSTRAINT business_subscription_period_check CHECK (expire_at > starts_at),
  CONSTRAINT business_subscription_no_overlap
    EXCLUDE USING gist (id_business WITH =, tstzrange(starts_at, expire_at) WITH &&)
);
CREATE UNIQUE INDEX business_subscription_one_free ON public.business_subscription (id_business) WHERE payment_ref IS NULL;
ALTER TABLE public.business_subscription ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_subscription_staff_read ON public.business_subscription FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business_with(ARRAY['view_reports'])));
GRANT SELECT ON public.business_subscription TO authenticated;

-- triggers/fn_raise_immutable.sql: business_subscription is append-only (a receipt is never edited)
CREATE TRIGGER trg_business_subscription_immutable BEFORE UPDATE OR DELETE ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable();

-- triggers/fn_business_subscription_period.sql
CREATE FUNCTION public.fn_business_subscription_period()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_until timestamptz;
BEGIN
  SELECT subscribed_until INTO v_until FROM public.business WHERE id = NEW.id_business FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('business %s not found', NEW.id_business), 'business', NEW.id_business);
  END IF;
  NEW.starts_at := GREATEST(v_until, pg_catalog.now());   -- GREATEST skips NULL: a business with no month yet starts now
  NEW.expire_at := NEW.starts_at + interval '1 month';
  NEW.created_at := pg_catalog.now();
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_subscription_period() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_period() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_period BEFORE INSERT ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_period();

-- triggers/fn_business_subscription_apply.sql
CREATE FUNCTION public.fn_business_subscription_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- months follow one another (the period trigger and the no-overlap rule), so the newest month ends last
  UPDATE public.business SET subscribed_until = NEW.expire_at WHERE id = NEW.id_business;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_business_subscription_apply() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscription_apply() FROM PUBLIC;
CREATE TRIGGER trg_business_subscription_apply AFTER INSERT ON public.business_subscription
  FOR EACH ROW EXECUTE FUNCTION public.fn_business_subscription_apply();

-- triggers/fn_business_subscribed_until_guard.sql
CREATE FUNCTION public.fn_business_subscribed_until_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.subscribed_until IS DISTINCT FROM (SELECT pg_catalog.max(expire_at) FROM public.business_subscription WHERE id_business = NEW.id) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_LOCKED',
      pg_catalog.format('business %s: the paid time changes only with a subscription row', NEW.id), 'business', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_subscribed_until_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_subscribed_until_guard() FROM PUBLIC;
CREATE TRIGGER trg_business_subscribed_until_guard BEFORE UPDATE ON public.business
  FOR EACH ROW WHEN (OLD.subscribed_until IS DISTINCT FROM NEW.subscribed_until)
  EXECUTE FUNCTION public.fn_business_subscribed_until_guard();
CREATE TRIGGER trg_business_subscribed_until_insert BEFORE INSERT ON public.business
  FOR EACH ROW WHEN (NEW.subscribed_until IS NOT NULL)
  EXECUTE FUNCTION public.fn_business_subscribed_until_guard();

-- triggers/fn_require_subscription_row.sql: the cloud-only tables
CREATE TRIGGER trg_reservation_order_pending_subscription BEFORE INSERT ON public.reservation_order_pending
  FOR EACH ROW EXECUTE FUNCTION public.fn_require_subscription_row();
CREATE TRIGGER trg_join_table_subscription BEFORE INSERT ON public.join_table
  FOR EACH ROW EXECUTE FUNCTION public.fn_require_subscription_row();
CREATE TRIGGER trg_customer_chat_subscription BEFORE INSERT ON public.customer_chat
  FOR EACH ROW EXECUTE FUNCTION public.fn_require_subscription_row();

-- rpc/record_subscription_payment.sql
CREATE FUNCTION public.record_subscription_payment(p_id_business bigint, p_id_subscription_plan bigint, p_payment_ref text,
  p_amount bigint, p_currency_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.business_subscription%ROWTYPE; p public.subscription_plan%ROWTYPE;
BEGIN
  IF p_id_business IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'no business', 'business', NULL); END IF;
  PERFORM public.fn_block_on_lockdown(p_id_business);
  IF pg_catalog.btrim(COALESCE(p_payment_ref, '')) = '' OR pg_catalog.char_length(p_payment_ref) > 255 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a payment id of 1 to 255 characters', 'business_subscription', NULL);
  END IF;
  -- the provider sends its message again after a timeout: the second one returns the month the first one saved
  SELECT * INTO s FROM public.business_subscription WHERE payment_ref = p_payment_ref;
  IF FOUND THEN
    IF s.id_business <> p_id_business THEN
      PERFORM public.fn_raise('INVALID_VALUE', 'this payment id belongs to another business', 'business_subscription', NULL);
    END IF;
    RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at);
  END IF;
  SELECT * INTO p FROM public.subscription_plan WHERE id = p_id_subscription_plan;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('plan %s not found', p_id_subscription_plan), 'subscription_plan', p_id_subscription_plan);
  END IF;
  IF p_amount IS DISTINCT FROM p.fee OR p_currency_code IS DISTINCT FROM p.currency_code THEN
    PERFORM public.fn_raise('PAYMENT_MISMATCH', pg_catalog.format('paid %s %s, the plan costs %s %s', p_amount, p_currency_code, p.fee, p.currency_code),
      'subscription_plan', p.id);
  END IF;
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (p_id_business, p.id, p.fee, p.currency_code, p_payment_ref, pg_catalog.now(), pg_catalog.now())   -- dates: set by the table
  RETURNING * INTO s;
  RETURN pg_catalog.jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'expire_at', s.expire_at);
END
$$;
ALTER FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_subscription_payment(bigint, bigint, text, bigint, text) TO fasolya_billing;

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
  -- SUBSCRIPTION RULE: the free first month; its dates are set by the table (trg_business_subscription_period)
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  SELECT v_id, sp.id, 0, sp.currency_code, NULL, pg_catalog.now(), pg_catalog.now() FROM public.subscription_plan sp WHERE sp.is_default;
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;
ALTER FUNCTION public.register_business(text, text, text, text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_business(text, text, text, text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_business(text, text, text, text, text, integer) TO authenticated;

-- rpc/apply_sync_batch.sql
CREATE OR REPLACE FUNCTION public.apply_sync_batch(p_rows jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claims jsonb := auth.jwt(); v_biz bigint; v_server uuid; v_type public.sync_type; x jsonb; v_t text; v_cols text; v_pk text;
  v_set text; v_n integer := 0; v_queue bigint; v_dropped jsonb := '[]'::jsonb; v_ins integer; v_same boolean; v_append boolean;
  v_top bigint;
BEGIN
  IF COALESCE(v_claims ->> 'login_kind', '') <> 'sync' THEN PERFORM public.fn_raise('NO_PERMISSION', 'not a sync account', NULL, NULL); END IF;
  v_biz := NULLIF(v_claims ->> 'id_business', '')::bigint;
  PERFORM pg_catalog.pg_advisory_xact_lock(v_biz);
  SELECT s.id_local_server, b.sync_type INTO v_server, v_type FROM public.business_sync s JOIN public.business b ON b.id = s.id_business
   WHERE s.id_business = v_biz;
  IF v_server IS NULL OR v_server::text <> COALESCE(v_claims ->> 'id_local_server', '') THEN
    PERFORM public.fn_raise('SERVER_REPLACED', 'this server is not the business''s active server', 'business_sync', v_biz);
  END IF;
  IF v_type <> 'hybrid' THEN PERFORM public.fn_raise('SYNC_NOT_HYBRID', 'the cloud is this business''s source of truth now', 'business', v_biz); END IF;
  -- SUBSCRIPTION RULE (0114): no paid time, no sync. The rows stay in the shop's sync_queue and are sent, in order, once the
  -- business pays (read here, not through fn_require_subscription: this function's owner owns no other function)
  IF NOT EXISTS (SELECT 1 FROM public.business WHERE id = v_biz AND subscribed_until > pg_catalog.now()) THEN
    PERFORM public.fn_raise('SUBSCRIPTION_EXPIRED', 'no paid time left: sync waits until the business subscribes', 'business', v_biz);
  END IF;
  -- SYNC PUSH CHECK, once for the whole batch: the business of every row; rows for tables outside group 1 are dropped
  FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) LOOP
    IF (x -> 'payload' ->> 'id_business') IS DISTINCT FROM v_biz::text THEN
      PERFORM public.fn_raise('SYNC_WRONG_BUSINESS', 'a row of another business, or with none', 'sync_queue', (x ->> 'queue_id')::bigint);
    END IF;
  END LOOP;
  -- SYNC PUSH SESSION RULE: the cloud saves exactly what the local server sent. Every trigger of group 1 skips while this
  -- flag is on and the role is fasolya_sync_apply (their WHEN clause, 0033); hosted Supabase refuses session_replication_role.
  PERFORM pg_catalog.set_config('app.sync_push', 'on', true);
  BEGIN
    FOR x IN SELECT * FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]')) ORDER BY (value ->> 'queue_id')::bigint LOOP
      v_queue := (x ->> 'queue_id')::bigint;
      v_t := x ->> 'table_name';
      IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
                      JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                     WHERE n.nspname = 'public' AND c.relname = v_t AND tg.tgname = 'trg_' || v_t || '_mirror_guard') THEN
        v_dropped := v_dropped || pg_catalog.jsonb_build_object('queue_id', v_queue, 'table_name', v_t);
        CONTINUE;
      END IF;
      SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY a.attnum) INTO v_pk
        FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
       WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary;
      IF x ->> 'op' = 'delete' THEN
        EXECUTE pg_catalog.format('DELETE FROM public.%I t USING pg_catalog.jsonb_populate_record(NULL::public.%I, $1) p WHERE %s',
          v_t, v_t, (SELECT pg_catalog.string_agg(pg_catalog.format('t.%1$I = p.%1$I', a.attname), ' AND ')
                       FROM pg_catalog.pg_index i JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
                      WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary))
          USING x -> 'payload';
      ELSE
        -- only the payload's columns: an older local server's payload leaves a newer cloud column alone (RULE 4)
        SELECT pg_catalog.string_agg(pg_catalog.quote_ident(a.attname), ', ' ORDER BY a.attnum),
               pg_catalog.string_agg(pg_catalog.format('%1$I = EXCLUDED.%1$I', a.attname), ', ' ORDER BY a.attnum)
          INTO v_cols, v_set
          FROM pg_catalog.pg_attribute a WHERE a.attrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND a.attnum > 0
           AND NOT a.attisdropped AND (x -> 'payload') ? a.attname;
        v_append := EXISTS (SELECT 1 FROM pg_catalog.pg_trigger tg JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
                             WHERE c.relname = v_t AND c.relnamespace = 'public'::regnamespace AND tg.tgname = 'trg_' || v_t || '_immutable');
        IF v_append THEN
          EXECUTE pg_catalog.format('INSERT INTO public.%I (%s) SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1) ON CONFLICT (%s) DO NOTHING',
            v_t, v_cols, v_cols, v_t, v_pk) USING x -> 'payload';
          GET DIAGNOSTICS v_ins = ROW_COUNT;
          IF v_ins = 0 THEN   -- a retry, or an id collision: compare the shared columns, both written out by the cloud
            EXECUTE pg_catalog.format('SELECT (SELECT pg_catalog.jsonb_object_agg(k, v) FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(t)) e(k, v) WHERE $1 ? k)
                = (SELECT pg_catalog.jsonb_object_agg(k, v) FROM pg_catalog.jsonb_each(pg_catalog.to_jsonb(p)) e(k, v) WHERE $1 ? k)
                FROM public.%I t, pg_catalog.jsonb_populate_record(NULL::public.%I, $1) p WHERE (%s) = (SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1))',
              v_t, v_t, (SELECT pg_catalog.string_agg('t.' || pg_catalog.quote_ident(a.attname), ', ') FROM pg_catalog.pg_index i
                           JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
                          WHERE i.indrelid = ('public.' || pg_catalog.quote_ident(v_t))::regclass AND i.indisprimary), v_pk, v_t)
              INTO v_same USING x -> 'payload';
            IF NOT COALESCE(v_same, false) THEN
              RAISE EXCEPTION 'id collision on % %: the cloud already has a different row', v_t, x -> 'payload' ->> 'id';
            END IF;
          END IF;
        ELSE
          EXECUTE pg_catalog.format('INSERT INTO public.%I (%s) SELECT %s FROM pg_catalog.jsonb_populate_record(NULL::public.%I, $1) ON CONFLICT (%s) DO UPDATE SET %s',
            v_t, v_cols, v_cols, v_t, v_pk, v_set) USING x -> 'payload';
        END IF;
      END IF;
      v_n := v_n + 1;
    END LOOP;
  EXCEPTION WHEN OTHERS THEN
    -- FAILING ROW: say which queue row failed, so the worker marks only that one
    RAISE EXCEPTION USING MESSAGE = SQLERRM, ERRCODE = SQLSTATE,
      DETAIL = pg_catalog.json_build_object('code', 'SYNC_ROW_FAILED', 'table', 'sync_queue', 'id', v_queue)::text;
  END;
  PERFORM pg_catalog.set_config('app.sync_push', 'off', true);
  -- SYNC POSITION RULE: saved with the rows, so a restore of the cloud moves it back together with them; never lowered here
  -- (a retry re-sends lower ids)
  SELECT pg_catalog.max((value ->> 'queue_id')::bigint) INTO v_top FROM pg_catalog.jsonb_array_elements(COALESCE(p_rows, '[]'));
  UPDATE public.business_sync SET last_applied_queue_id = GREATEST(last_applied_queue_id, v_top), updated_at = pg_catalog.now()
   WHERE id_business = v_biz RETURNING last_applied_queue_id INTO v_top;
  IF pg_catalog.jsonb_array_length(v_dropped) > 0 THEN
    PERFORM public.log_system_error(v_biz, 'sync', 'SYNC_TABLE_REFUSED', 'sync push rows for tables that never sync were dropped',
      pg_catalog.jsonb_build_object('rows', v_dropped), 'critical');
  END IF;
  RETURN pg_catalog.jsonb_build_object('applied', v_n, 'dropped', v_dropped, 'last_applied_queue_id', v_top);
END
$$;
-- Its own owner, which owns no other function (RPC ONLY RULE point 5): the cloud's triggers skip a sync push only
-- while the current role is exactly fasolya_sync_apply (0025, 0033).
ALTER FUNCTION public.apply_sync_batch(jsonb) OWNER TO fasolya_sync_apply;
REVOKE ALL ON FUNCTION public.apply_sync_batch(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.apply_sync_batch(jsonb) TO authenticated;

-- rpc/approve_online_order_cloud.sql
CREATE OR REPLACE FUNCTION public.approve_online_order_cloud(p_order_group uuid, p_rejected jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; f public.reservation_order_pending%ROWTYPE; v_lines jsonb; v_res jsonb := '{}'::jsonb; v_rej bigint[]; v_n integer;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('online_orders');
  PERFORM public.fn_require_subscription(l.o_id_business);   -- SUBSCRIPTION RULE: no online orders without paid time (0114)
  PERFORM 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id FOR UPDATE;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 OR EXISTS (SELECT 1 FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group
       AND (status <> 'pending' OR (is_gift_wish AND id_customer_gifter IS NULL))) THEN
    PERFORM public.fn_raise('ORDER_NOT_PENDING', 'this order was cancelled or handled already', 'reservation_order_pending', NULL);
  END IF;
  SELECT pg_catalog.array_agg((x ->> 'id')::bigint) INTO v_rej FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x;
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x WHERE pg_catalog.btrim(COALESCE(x ->> 'reason', '')) = '') THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'give a reason for each unticked item', 'reservation_order_pending', NULL);
  END IF;
  SELECT * INTO f FROM public.reservation_order_pending WHERE id_business = l.o_id_business AND order_group = p_order_group ORDER BY id LIMIT 1;
  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity, 'note', note,
           'price_shown', price_shown) ORDER BY id)
    INTO v_lines FROM public.reservation_order_pending
   WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  IF v_lines IS NOT NULL THEN
    IF f.is_gift_wish THEN
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, 'on_site', f.id_customer_gifter, f.id_reservation_gifter,
        NULL, NULL, f.id_reservation);
    ELSE
      v_res := public.approve_online_order(l.o_id_business, l.o_id_staff, v_lines, f.order_type, f.id_customer, f.id_reservation,
        f.delivery_phone, f.delivery_address, NULL);
    END IF;
    UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(), updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND order_group = p_order_group AND NOT (id = ANY (COALESCE(v_rej, '{}')));
  END IF;
  UPDATE public.reservation_order_pending p SET status = 'rejected', id_staff_approved = l.o_id_staff, approved_at = pg_catalog.now(),
         rejected_reason = x ->> 'reason', id_reservation_gifter = NULL, id_customer_gifter = NULL, updated_at = pg_catalog.now()
    FROM pg_catalog.jsonb_array_elements(COALESCE(p_rejected, '[]')) x
   WHERE p.id_business = l.o_id_business AND p.order_group = p_order_group AND p.id = (x ->> 'id')::bigint;
  RETURN v_res || pg_catalog.jsonb_build_object('rejected', pg_catalog.to_jsonb(COALESCE(v_rej, '{}')));
END
$$;
ALTER FUNCTION public.approve_online_order_cloud(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_online_order_cloud(uuid, jsonb) TO authenticated;

-- rpc/get_business.sql
CREATE OR REPLACE FUNCTION public.get_business(p_organization_slug text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_login();

  RETURN (SELECT pg_catalog.jsonb_build_object('id', b.id, 'name', b.name, 'type', t.name, 'is_closed', b.closed_at IS NOT NULL,
                                            'takes_orders', b.closed_at IS NULL AND COALESCE(b.subscribed_until > pg_catalog.now(), false))
            FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.organization_slug = p_organization_slug);
END
$$;
ALTER FUNCTION public.get_business(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_business(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_business(text) TO authenticated;

-- every business that signed up before this migration gets its free month now, so none is cut off by the update
INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
SELECT b.id, sp.id, 0, sp.currency_code, NULL, pg_catalog.now(), pg_catalog.now()
  FROM public.business b CROSS JOIN public.subscription_plan sp
 WHERE sp.is_default AND b.closed_at IS NULL
   AND NOT EXISTS (SELECT 1 FROM public.business_subscription s WHERE s.id_business = b.id)
 ORDER BY b.id;

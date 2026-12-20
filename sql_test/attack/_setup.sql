-- sql_test/attack/_setup.sql — shared setup of the attack suite (pgTAP). Part of: database tests
-- (CLAUDE.md, Build order step 1). Every attack file starts with BEGIN; \ir _setup.sql and ends with
-- ROLLBACK, so pgTAP, the atk helpers and the seed below never stay in any database (the dev Supabase
-- project stays exactly what the migrations built, SQL FIRST RULE).
--
-- Helpers (schema atk, run as the database owner; they switch to the login role themselves):
--   atk.staff(b, s) / atk.owner(b) / atk.cust(uuid) / atk.server(b, kind, server) / atk.anon()
--                                  the JWT claims of that login
--   atk.run(claims, sql)           runs sql AS that login (SET LOCAL ROLE authenticated, or anon) and
--                                  returns 'ok', or the DETAIL code (fn_raise), or the SQLSTATE
--   atk.val(claims, sql)           runs sql as that login and returns its jsonb result (fails the file
--                                  on error: used to build a scenario)
--   atk.q(claims, sql)             runs a one-value SELECT as that login: its value as text, or the code
--   atk.fp()                       fingerprint of every row of every public table (no partial writes)
--   atk.refused(claims, sql, code, label)   pgTAP: refused with that code AND no row changed anywhere
--   atk.allowed(claims, sql, label)         pgTAP: succeeds
--   atk.ctx(key) / atk.put(key, val)        ids found while seeding
--   atk.admin_fresh()              the admin tables as a new database has them; every admin file calls it first
--   atk.drift()                    M03: every cache of the four businesses that differs from its true count (the nightly
--                                  check's own finder, fn_reconcile_find); '' when everything adds up
--
-- Seed: four businesses that use THE SAME row ids (BUSINESS ISOLATION RULE), one per business type:
--   901 restaurant 'atk-rest', 902 clinic 'atk-clinic', 903 retailer 'atk-shop', 904 hotel 'atk-hotel'.
--   In each: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); owner (made at sign-up, id varies);
--   staff 5001 'waiter' (take_orders, cancel_order_line, take_payment), 5002 'nobody' (no permission),
--   5003 'all' (every permission; still not the owner), 5004 'suspended', 5005 'removed';
--   menu 5000; product 5000 cola (finished, 1,500), 5001 dish (prepared, 15,000, cost 5,000);
--   supplier 5000, invoice 5000 with cola batches 5000 (7 at 750) and 5001 (3 at 800, expires tomorrow);
--   places 5000 (no. 5) and 5001 (no. 6); business customer 5000 'Ahmed'; booking 5000 (pending, place 5000);
--   open bills 5000 (place 5000) and 5001 (place 5001), each with one cola.
--   Customers (cloud only): c1, c2 seated on 901's bills 5000 / 5001; c3, c4 on 902's bills 5000 / 5001;
--   c5 with a phone and an address, seated nowhere; c6 never registered as a customer row.

CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL client_min_messages = warning;
DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN CREATE ROLE anon NOLOGIN; END IF; END $$;

CREATE SCHEMA atk;
CREATE TABLE atk.k (key text PRIMARY KEY, val text);
CREATE FUNCTION atk.put(p_key text, p_val text) RETURNS void LANGUAGE sql AS
  $$ INSERT INTO atk.k VALUES (p_key, p_val) ON CONFLICT (key) DO UPDATE SET val = EXCLUDED.val $$;
CREATE FUNCTION atk.ctx(p_key text) RETURNS text LANGUAGE sql STABLE AS $$ SELECT val FROM atk.k WHERE key = p_key $$;

CREATE FUNCTION atk.staff(p_b bigint, p_s bigint) RETURNS jsonb LANGUAGE sql AS
  -- a POS token as the login server signs it: issued now, for one 8-hour shift (STAFF TOKEN RULE)
  $$ SELECT jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'id_business', p_b, 'id_staff', p_s,
       'iat', floor(extract(epoch FROM now())), 'exp', floor(extract(epoch FROM now())) + 8 * 3600) $$;
CREATE FUNCTION atk.owner(p_b bigint) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT atk.staff(p_b, (SELECT id FROM public.staff WHERE id_business = p_b AND is_admin)) $$;
-- the owner's own Supabase login (business.email) made p_age ago with p_method: 'otp' for an email code, or 'password'
-- for a login made through Supabase's own sign-up, which counts for nothing (OWNER REAUTH RULE, EMAIL CODE LOGIN RULE)
CREATE FUNCTION atk.owner_email(p_b bigint, p_age interval DEFAULT '0', p_method text DEFAULT 'otp') RETURNS jsonb LANGUAGE sql AS
  $$ SELECT atk.owner(p_b) || jsonb_build_object('email', (SELECT email FROM public.business WHERE id = p_b),
       'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', extract(epoch FROM now() - p_age)))) $$;
CREATE FUNCTION atk.cust(p_id uuid) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('sub', p_id, 'role', 'authenticated', 'email', p_id || '@atk.test') $$;
CREATE FUNCTION atk.server(p_b bigint, p_kind text, p_server uuid) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT jsonb_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'id_business', p_b,
                               'login_kind', p_kind, 'id_local_server', p_server) $$;
-- a shop PC called p_name: the secret it sends, and the id the cloud makes from it (SHOP PC SECRET RULE); written here on its
-- own, not with fn_shop_pc_id, so a change there is found
CREATE FUNCTION atk.secret(p_name text) RETURNS text LANGUAGE sql IMMUTABLE AS
  $$ SELECT rtrim(translate(encode(sha256(('atk ' || p_name)::bytea), 'base64'), '+/', '-_'), '=') $$;
CREATE FUNCTION atk.pc(p_name text) RETURNS uuid LANGUAGE sql IMMUTABLE AS
  $$ SELECT left(encode(sha256(atk.secret(p_name)::bytea), 'hex'), 32)::uuid $$;
CREATE FUNCTION atk.anon() RETURNS jsonb LANGUAGE sql AS $$ SELECT '{"role":"anon"}'::jsonb $$;

-- The one place a statement runs as a login. Errors roll back only this statement (sub-transaction).
CREATE FUNCTION atk.run(p_claims jsonb, p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_detail text; v_state text; v_role text := COALESCE(p_claims ->> 'role', 'authenticated');
BEGIN
  PERFORM set_config('request.jwt.claims', COALESCE(p_claims, '{}')::text, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', v_role);
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;   -- the closed-bill balance check is deferred; force it now
    SET CONSTRAINTS ALL DEFERRED;
    RESET ROLE;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $$;

-- Like atk.run, but ALWAYS undoes the statement, even when it succeeds (the permission matrix calls
-- functions such as close_business() that must never really run there).
CREATE FUNCTION atk.try(p_claims jsonb, p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_detail text; v_state text; v_role text := COALESCE(p_claims ->> 'role', 'authenticated');
BEGIN
  PERFORM set_config('request.jwt.claims', COALESCE(p_claims, '{}')::text, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', v_role);
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    IF v_state = 'P0999' THEN RETURN 'ok'; END IF;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $$;

CREATE FUNCTION atk.val(p_claims jsonb, p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE v jsonb; v_role text := COALESCE(p_claims ->> 'role', 'authenticated');
BEGIN
  PERFORM set_config('request.jwt.claims', COALESCE(p_claims, '{}')::text, true);
  EXECUTE format('SET LOCAL ROLE %I', v_role);
  EXECUTE p_sql INTO v;
  RESET ROLE;
  RETURN v;
END $$;

-- A bought product, made the one way a business makes it (MENU MAKES PREPARED RULE, 0357): on a supplier's paper
-- (receive_stock_lines on invoice 5000 of the login's business), its first batch then removed, so it has no stock.
CREATE FUNCTION atk.bought(p_claims jsonb, p_id_menu bigint, p_name jsonb, p_unit text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  v := atk.val(p_claims, format('SELECT public.receive_stock_lines(gen_random_uuid(), 5000, %L)', jsonb_build_array(jsonb_build_object(
         'name', p_name, 'id_menu', p_id_menu, 'unit', p_unit, 'quantity', 1, 'total', 0))));
  PERFORM atk.val(p_claims, format('SELECT public.delete_unused_batch(%s)', v -> 'batches' -> 0 ->> 'id_product_finish'));
  RETURN (v -> 'batches' -> 0 ->> 'id_product')::bigint;
END $f$;

CREATE FUNCTION atk.q(p_claims jsonb, p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; v_detail text; v_state text; v_role text := COALESCE(p_claims ->> 'role', 'authenticated');
BEGIN
  PERFORM set_config('request.jwt.claims', COALESCE(p_claims, '{}')::text, true);
  BEGIN
    EXECUTE format('SET LOCAL ROLE %I', v_role);
    EXECUTE p_sql INTO v;
    RESET ROLE;
    RETURN v;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $$;

CREATE FUNCTION atk.fp() RETURNS text LANGUAGE plpgsql AS $$
DECLARE t record; r text := ''; v text;
BEGIN
  FOR t IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relkind = 'r' ORDER BY 1 LOOP
    EXECUTE format('SELECT md5(COALESCE(string_agg(md5(x::text), '','' ORDER BY md5(x::text)), '''')) FROM public.%I x', t.relname) INTO v;
    r := r || t.relname || ':' || v || ';';
  END LOOP;
  RETURN md5(r);
END $$;

CREATE FUNCTION atk.refused(p_claims jsonb, p_sql text, p_code text, p_label text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_before text := atk.fp(); v_got text; v_after text;
BEGIN
  v_got := atk.run(p_claims, p_sql);
  v_after := atk.fp();
  RETURN is(v_got || CASE WHEN v_before = v_after THEN '' ELSE ' (DATA CHANGED)' END, p_code, p_label);
END $$;

CREATE FUNCTION atk.drift() RETURNS text LANGUAGE sql AS $$
  SELECT COALESCE(string_agg(b || ':' || k || ':' || f.id, ' ' ORDER BY b, k, f.id), '')
    FROM generate_series(901, 904) b, unnest(ARRAY['batch', 'product', 'bill', 'invoice', 'supplier_summary', 'summary', 'customer']) k,
         LATERAL public.fn_reconcile_find(b, k) f $$;

-- the shop PC's own new totals for a hybrid business, pushed by sync after a test pushed money rows alone: every bill, drawer
-- and customer whose stored total differs from its rows is sent with its true values, as the shop PC sends the totals it
-- counted (the cloud's own totals triggers skip sync pushes). Why: a test that pushes only the money row leaves the cloud's
-- totals behind, which the STORED TOTALS check (run.sh) would report. The queue ids start at p_queue.
CREATE FUNCTION atk.push_totals(p_b bigint, p_queue bigint) RETURNS text LANGUAGE sql AS $$
  SELECT atk.run(atk.server(p_b, 'sync', ('bbbbbbbb-0000-4000-8000-' || lpad(p_b::text, 12, '0'))::uuid),
    format('SELECT public.apply_sync_batch(%L)', COALESCE(jsonb_agg(jsonb_build_object('queue_id', p_queue + n - 1, 'table_name', t, 'op', 'upsert',
      'payload', row) ORDER BY n), '[]')::text))
    FROM (SELECT row_number() OVER () AS n, x.t, x.row FROM (
      SELECT 'reservation' AS t, to_jsonb(r) || public.fn_reconcile_truth(p_b, 'bill', r.id) AS row
        FROM public.fn_reconcile_find(p_b, 'bill') f JOIN public.reservation r ON r.id_business = p_b AND r.id = f.id
      UNION ALL SELECT 'business_summary', to_jsonb(s) || public.fn_reconcile_truth(p_b, 'summary', s.id_currency)
        FROM public.fn_reconcile_find(p_b, 'summary') f JOIN public.business_summary s ON s.id_business = p_b AND s.id_currency = f.id
      UNION ALL SELECT 'business_customer', to_jsonb(c) || public.fn_reconcile_truth(p_b, 'customer', c.id)
        FROM public.fn_reconcile_find(p_b, 'customer') f JOIN public.business_customer c ON c.id_business = p_b AND c.id = f.id) x) y $$;

CREATE FUNCTION atk.allowed(p_claims jsonb, p_sql text, p_label text) RETURNS text LANGUAGE sql AS
  $$ SELECT is(atk.run(p_claims, p_sql), 'ok', p_label) $$;

-- ---------------------------------------------------------------- seed
DO $$
DECLARE b bigint; t bigint;
BEGIN
  FOR b, t IN SELECT x.b, bt.id FROM (VALUES (901, 'restaurant', 'atk-rest'), (902, 'clinic', 'atk-clinic'),
                                             (903, 'retailer', 'atk-shop'), (904, 'hotel', 'atk-hotel')) x(b, n, s)
                JOIN public.business_type bt ON bt.name = x.n LOOP
    INSERT INTO public.business (id, organization_slug, email, name, id_business_type, timezone, sync_type)
    VALUES (b, (ARRAY['atk-rest', 'atk-clinic', 'atk-shop', 'atk-hotel'])[b - 900], 'owner' || b || '@atk.test',
            'Attack ' || b, t, 'Asia/Baghdad', 'cloud');
    -- SUBSCRIPTION RULE (0114): on the cloud a business needs paid time to add bills, products, suppliers, invoices and
    -- bookings; give it its free month, as register_business does (the table exists only on the cloud)
    IF pg_catalog.to_regclass('public.business_subscription') IS NOT NULL THEN
      EXECUTE 'INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, starts_at, expire_at)
               SELECT $1, id, 0, currency_code, now(), now() FROM public.subscription_plan WHERE is_default' USING b;
    END IF;
    INSERT INTO public.currency (id, id_business, code, symbol, is_base) VALUES (5000, b, 'IQD', 'IQD', true);
    INSERT INTO public.currency (id, id_business, code, symbol) VALUES (5001, b, 'USD', '$');
    INSERT INTO public.exchange_rate (id_business, id_currency_from, id_currency_to, rate) VALUES (b, 5001, 5000, 1310);
    INSERT INTO public.staff (id, id_business, username, password_hash, is_active, is_deleted) VALUES
      (5001, b, 'waiter', 'x', true, false), (5002, b, 'nobody', 'x', true, false), (5003, b, 'all', 'x', true, false),
      (5004, b, 'suspended', 'x', false, false), (5005, b, 'removed', 'x', false, true);
    INSERT INTO public.access_permission (id_business, id_staff, id_access_list)
      SELECT b, 5001, id FROM public.access_list WHERE code IN ('take_orders', 'cancel_order_line', 'take_payment')
      UNION ALL SELECT b, 5003, id FROM public.access_list
      UNION ALL SELECT b, 5004, id FROM public.access_list
      UNION ALL SELECT b, 5005, id FROM public.access_list;
    INSERT INTO public.menu (id, id_business, name) VALUES (5000, b, '{"en":"Kitchen","ar":"-","syr":"-","ku":"-"}');
    INSERT INTO public.product (id, id_business, id_menu, name, unit, is_prepared) VALUES
      (5000, b, 5000, '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'piece', false),
      (5001, b, 5000, '{"en":"Dish","ar":"-","syr":"-","ku":"-"}', 'piece', true);
    INSERT INTO public.product_price (id_business, id_product, price) VALUES (b, 5000, 1500), (b, 5001, 15000);
    INSERT INTO public.product_prep (id_business, id_product, cost) VALUES (b, 5001, 5000);
    INSERT INTO public.supplier (id, id_business, name) VALUES (5000, b, 'Al-Noor');
    INSERT INTO public.invoice (id, id_business, id_supplier, id_currency, exchange_rate, inv_num) VALUES (5000, b, 5000, 5000, 1, 0);
    INSERT INTO public.product_finish (id, id_business, id_product, id_invoice, quantity, item_left, cost, cost_base, expiry_date) VALUES
      (5000, b, 5000, 5000, 7, 0, 750, 0, NULL),
      (5001, b, 5000, 5000, 3, 0, 800, 0, current_date + 1);
    INSERT INTO public.place (id, id_business, number) VALUES (5000, b, 5), (5001, b, 6);
    INSERT INTO public.business_customer (id, id_business, name, phone_number) VALUES (5000, b, 'Ahmed', '07700000000');
    INSERT INTO public.booking (id, id_business, id_place, booked_for, people_count, booker_name)
    VALUES (5000, b, 5000, now() + interval '2 days', 2, 'Sara');
    INSERT INTO public.reservation (id, id_business, order_type, id_place) VALUES (5000, b, 'on_site', 5000), (5001, b, 'on_site', 5001);
  END LOOP;
END $$;

-- one cola on each open bill, sold through the real sale logic by each business's owner
DO $$
DECLARE b bigint; r bigint;
BEGIN
  FOR b IN 901..904 LOOP
    FOREACH r IN ARRAY ARRAY[5000, 5001] LOOP
      PERFORM atk.val(atk.owner(b), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')', r));
    END LOOP;
  END LOOP;
END $$;

-- customers (cloud only)
DO $$
DECLARE c text; i int := 0;
BEGIN
  IF to_regclass('public.customer') IS NULL THEN RETURN; END IF;
  FOREACH c IN ARRAY ARRAY['c1', 'c2', 'c3', 'c4', 'c5'] LOOP
    i := i + 1;
    INSERT INTO public.customer (id, email, name, nickname)
    VALUES (('00000000-0000-4000-8000-0000000000' || c)::uuid, c || '@atk.test', 'Customer ' || c, 'nick_' || c);
  END LOOP;
  INSERT INTO public.customer_contact (id, id_customer, phone_number) VALUES (5000, '00000000-0000-4000-8000-0000000000c5', '07711111111'),
                                                                            (5001, '00000000-0000-4000-8000-0000000000c1', '07722222222');
  -- CITY LIST RULE (0118): an address picks its city from the list
  INSERT INTO public.customer_location (id, id_customer, id_city, street)
  SELECT v.id, v.c::uuid, (SELECT id FROM public.city WHERE name_en = 'Erbil'), v.s
    FROM (VALUES (5000, '00000000-0000-4000-8000-0000000000c5', 'Street 5'), (5001, '00000000-0000-4000-8000-0000000000c1', 'Street 1')) v(id, c, s);
  PERFORM atk.val(atk.cust('00000000-0000-4000-8000-0000000000c1'), format('SELECT public.join_reservation(901, 5000, %L)',
    (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)));
  PERFORM atk.val(atk.cust('00000000-0000-4000-8000-0000000000c2'), format('SELECT public.join_reservation(901, 5001, %L)',
    (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5001)));
  PERFORM atk.val(atk.cust('00000000-0000-4000-8000-0000000000c3'), format('SELECT public.join_reservation(902, 5000, %L)',
    (SELECT join_token FROM public.reservation WHERE id_business = 902 AND id = 5000)));
  PERFORM atk.val(atk.cust('00000000-0000-4000-8000-0000000000c4'), format('SELECT public.join_reservation(902, 5001, %L)',
    (SELECT join_token FROM public.reservation WHERE id_business = 902 AND id = 5001)));
  PERFORM atk.put('join_c1', (SELECT id::text FROM public.join_table WHERE id_business = 901 AND id_customer = '00000000-0000-4000-8000-0000000000c1'));
  PERFORM atk.put('join_c2', (SELECT id::text FROM public.join_table WHERE id_business = 901 AND id_customer = '00000000-0000-4000-8000-0000000000c2'));
  PERFORM atk.put('join_c3', (SELECT id::text FROM public.join_table WHERE id_business = 902 AND id_customer = '00000000-0000-4000-8000-0000000000c3'));
  PERFORM atk.put('join_c4', (SELECT id::text FROM public.join_table WHERE id_business = 902 AND id_customer = '00000000-0000-4000-8000-0000000000c4'));
END $$;

-- local servers (cloud): 901's active server; a replaced one is any other id. Seeded as the waiting PC first, then made
-- the server, as request_local_server and approve_local_server do (SERVER APPROVAL RULE: the table refuses a server that
-- never waited)
DO $$ BEGIN
  IF to_regclass('public.business_sync') IS NOT NULL THEN
    UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000901', pending_requested_by = 5001,
           pending_requested_at = now() WHERE id_business = 901;
    UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
           pending_requested_at = NULL WHERE id_business = 901;
  END IF;
END $$;

-- short names for the customers, used by every file
-- an account kept from before 0291, with no name or no nickname (customer_complete_check is NOT VALID, so such rows may exist
-- on a live cloud): written past the check, which is put back as it was; no function can make one any more
CREATE FUNCTION atk.legacy_customer(p_id uuid, p_name text, p_nickname text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  ALTER TABLE public.customer DROP CONSTRAINT customer_complete_check;
  UPDATE public.customer SET name = p_name, nickname = p_nickname WHERE id = p_id;
  ALTER TABLE public.customer ADD CONSTRAINT customer_complete_check CHECK (is_deleted
    OR (COALESCE(name ~ '[^[:space:]]', false) AND COALESCE(nickname ~ '[^[:space:]]', false))) NOT VALID;
END $$;
CREATE FUNCTION atk.c(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS
  $$ SELECT ('00000000-0000-4000-8000-0000000000c' || p_n)::uuid $$;
-- the admin tables as a new database has them (0379): support@fasolya.com not signed in yet, no other admin, no alert
-- address, no device, no open alert. Every admin file calls it first; its ROLLBACK puts the real rows back. Why: on the
-- development database the team really signs in and adds addresses, and a file that expects a new database fails there.
-- Example (2026-12-20): support@ was linked to the owner's own login, so every admin file got NO_PERMISSION at its first step.
-- Written past the functions: no function unlinks a login or forgets a device (the history in admin_action stays as it is).
CREATE FUNCTION atk.admin_fresh() RETURNS void LANGUAGE sql AS $$
  UPDATE public.admin_user SET id_auth_user = NULL WHERE email = 'support@fasolya.com';
  UPDATE public.admin_user SET disabled_at = COALESCE(disabled_at, now()), deleted_at = now()
    WHERE email <> 'support@fasolya.com' AND deleted_at IS NULL;
  UPDATE public.admin_alert_email SET removed_at = now(),
    id_admin_user_removed = (SELECT id FROM public.admin_user WHERE email = 'support@fasolya.com') WHERE removed_at IS NULL;
  DELETE FROM public.admin_push_subscription;
  DELETE FROM public.admin_alert;
$$;
RESET client_min_messages;

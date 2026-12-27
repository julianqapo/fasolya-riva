-- scripts/dev-seed.sql — made-up test data for trying the staff app on the DEVELOPMENT database only (DEVELOPMENT
-- DATABASE RULE: development data is made-up test data; never run on production). It makes, for an owner account that
-- already exists in the dev project (made by the owner in the dashboard, auto-confirmed):
--   the business "Riva Test Restaurant" (link riva-test, IQD), as sign-up does (register_business);
--   two menu sections and eight dishes with prices;
--   three test customers (no login accounts: customer rows only) with a phone and an address;
--   three app orders waiting for staff: two deliveries and a takeaway;
--   two staff logins for the Staff tab (made-up test values, dev only): the owner's POS login riva / Riva#2026, and the
--   waiter sara / Sara#2026 with the online_orders permission. Link name: riva-test.
-- Every row is made through the database's own functions, as the person who would make it (the owner, a customer),
-- with their login simulated here, exactly as the tests do: nothing is written straight into a table (RPC ONLY RULE).
-- It refuses to run twice (the link riva-test is taken).
--
-- Run (dev only):  psql "$FASOLYA_DEV_DB_URL" -v owner_email=you@example.com -f scripts/dev-seed.sql
-- A new waiting order later, to watch it arrive live:  psql "$FASOLYA_DEV_DB_URL" -f scripts/dev-new-order.sql
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('seed.owner_email', :'owner_email', true);

-- the login a function will see: a Supabase login (sub, email) and, for the owner, the claims the access token hook adds
CREATE FUNCTION pg_temp.as_login(p_claims jsonb, p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  PERFORM set_config('request.headers', '{"origin":"https://restaurant.fasolya.com"}', true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO r;
  RESET ROLE;
  RETURN r;
END $$;

DO $$
DECLARE
  v_email text := lower(current_setting('seed.owner_email'));
  v_uid uuid; v_b bigint; v_owner jsonb; v_staff bigint; v_kitchen bigint; v_drinks bigint; v_p bigint;
  v_erbil bigint := (SELECT id FROM public.city WHERE name_en = 'Erbil' LIMIT 1);
  v_cust uuid; v_c jsonb; v_contact bigint; v_loc bigint;
  v_products jsonb := '{}';
  d record;
  c record;
BEGIN
  SELECT id INTO v_uid FROM auth.users WHERE lower(email) = v_email AND email_confirmed_at IS NOT NULL;
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'No confirmed account for %: add it in the dev dashboard (Authentication > Users > Add user, auto confirm) first', v_email;
  END IF;

  -- sign-up, as the owner (BUSINESS REGISTRATION RULE)
  v_b := (pg_temp.as_login(jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'email', v_email),
    $q$SELECT public.register_business('Riva Test Restaurant', 'riva-test', 'Asia/Baghdad', 'IQD', 'IQD')$q$) ->> 'id_business')::bigint;
  SELECT id INTO v_staff FROM public.staff WHERE id_business = v_b AND is_admin;
  -- the owner's login as the access token hook makes it (custom_access_token_hook)
  v_owner := jsonb_build_object('sub', v_uid, 'role', 'authenticated', 'email', v_email, 'id_business', v_b, 'id_staff', v_staff);

  -- the owner's POS login, and a waiter who may answer app orders (STAFF PASSWORD RULE: 8+ characters, a letter, a
  -- number and a special character)
  PERFORM pg_temp.as_login(v_owner, $q$SELECT public.set_owner_pos_login('riva', 'Riva#2026')$q$);
  v_p := (pg_temp.as_login(v_owner, $q$SELECT public.add_staff('sara', 'Sara#2026')$q$) ->> 'id')::bigint;
  PERFORM pg_temp.as_login(v_owner, format('SELECT public.set_staff_permission(%s, %s, true)', v_p,
    (SELECT id FROM public.access_list WHERE code = 'online_orders')));

  v_kitchen := (pg_temp.as_login(v_owner, $q$SELECT public.create_menu(gen_random_uuid(),
    '{"en":"Kitchen","ar":"المطبخ","syr":"ܒܝܬ ܛܒܚܐ","ku":"چێشتخانە"}')$q$) ->> 'id')::bigint;
  v_drinks := (pg_temp.as_login(v_owner, $q$SELECT public.create_menu(gen_random_uuid(),
    '{"en":"Drinks","ar":"المشروبات","syr":"ܡܫܬܝܢ̈ܐ","ku":"خواردنەوەکان"}')$q$) ->> 'id')::bigint;

  -- made in the kitchen (is_prepared), so approving never waits on stock
  FOR d IN SELECT * FROM (VALUES
      ('grilled_chicken', 'kitchen', '{"en":"Grilled chicken","ar":"دجاج مشوي","syr":"ܬܪܢܓܘܠܬܐ ܡܫܘܝܬܐ","ku":"مریشکی برژاو"}', 'piece', 15000),
      ('kebab',           'kitchen', '{"en":"Kebab","ar":"كباب","syr":"ܟܒܒ","ku":"کەباب"}', 'piece', 14000),
      ('burger',          'kitchen', '{"en":"Burger","ar":"برغر","syr":"ܒܪܓܪ","ku":"بەرگەر"}', 'piece', 12000),
      ('hummus',          'kitchen', '{"en":"Hummus","ar":"حمص","syr":"ܚܡܨܐ","ku":"حومموس"}', 'piece', 5000),
      ('falafel',         'kitchen', '{"en":"Falafel","ar":"فلافل","syr":"ܦܠܦܠ","ku":"فەلافل"}', 'piece', 4000),
      ('lemon_mint',      'drinks',  '{"en":"Lemon mint","ar":"ليمون ونعناع","syr":"ܠܝܡܘܢ ܘܢܥܢܥ","ku":"لیمۆ و پونگ"}', 'piece', 3000),
      ('tea',             'drinks',  '{"en":"Tea","ar":"شاي","syr":"ܟܐܝ","ku":"چا"}', 'piece', 1500),
      ('ayran',           'drinks',  '{"en":"Ayran","ar":"لبن عيران","syr":"ܕܘܐ","ku":"دۆ"}', 'piece', 1500)
    ) x(key, menu, name, unit, price) LOOP
    v_p := (pg_temp.as_login(v_owner, format('SELECT public.create_product(gen_random_uuid(), %s, %L, %L)',
      CASE d.menu WHEN 'kitchen' THEN v_kitchen ELSE v_drinks END, d.name, d.unit)) ->> 'id')::bigint;
    PERFORM pg_temp.as_login(v_owner, format('SELECT public.set_product_price(%s, %s)', v_p, d.price));
    v_products := v_products || jsonb_build_object(d.key, v_p);
  END LOOP;

  -- three test customers (customer rows, no login accounts) and their waiting orders
  FOR c IN SELECT * FROM (VALUES
      ('Sara Youssef', 'sara@customer.test', '07501234567', '100m Street', 'Building 4, floor 2', 'delivery',
       '[{"p":"grilled_chicken","q":2,"note":"No onions"},{"p":"lemon_mint","q":2},{"p":"hummus","q":1}]'),
      ('Adam Karim', 'adam@customer.test', NULL, NULL, NULL, 'takeaway',
       '[{"p":"burger","q":1,"note":"Well done"},{"p":"tea","q":2}]'),
      ('Lina Hanna', 'lina@customer.test', '07709876543', 'Main Street, Ankawa', 'House 12', 'delivery',
       '[{"p":"falafel","q":4},{"p":"ayran","q":4,"note":"Cold, please"}]')
    ) x(name, email, phone, street, unit, kind, lines) LOOP
    v_cust := gen_random_uuid();
    v_c := jsonb_build_object('sub', v_cust, 'role', 'authenticated', 'email', c.email);
    PERFORM pg_temp.as_login(v_c, format('SELECT public.register_customer(%L, %L)', c.name, split_part(c.name, ' ', 1)));
    v_contact := NULL; v_loc := NULL;
    IF c.kind = 'delivery' THEN
      v_contact := (pg_temp.as_login(v_c, format('SELECT public.add_contact(%L)', c.phone)) ->> 'id')::bigint;
      v_loc := (pg_temp.as_login(v_c, format('SELECT public.add_location(%s, %L, %L)', v_erbil, c.street, c.unit)) ->> 'id')::bigint;
    END IF;
    PERFORM pg_temp.as_login(v_c, format('SELECT public.checkout_order(gen_random_uuid(), %s, %L, %L, %s, %s)', v_b,
      (SELECT jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id_product', (v_products ->> (l ->> 'p'))::bigint,
                                                             'quantity', (l ->> 'q')::numeric, 'note', l ->> 'note')))
         FROM jsonb_array_elements(c.lines::jsonb) l),
      c.kind, COALESCE(v_contact::text, 'NULL'), COALESCE(v_loc::text, 'NULL')));
  END LOOP;

  RAISE NOTICE 'Made business % (riva-test) with % waiting order lines', v_b,
    (SELECT count(*) FROM public.reservation_order_pending WHERE id_business = v_b AND status = 'pending');
END $$;
COMMIT;

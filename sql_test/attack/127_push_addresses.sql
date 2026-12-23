-- sql_test/attack/127_push_addresses.sql — where notifications may be sent (PUSH RULE point 9, 0394, cloud; security review 2026-12-22):
-- only to an address of a real push service, and at most 10 devices a person. Each refusal fails before 0394, when any address
-- was accepted in any number. Nothing is sent from here. The shop PC's and the admins' own ways: 52 and 118.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a statement written straight into a table, past every function: 'saved', a guard's code, or the SQLSTATE and the rule's name
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text; v_rule text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL, v_rule = CONSTRAINT_NAME;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state || ' ' || v_rule END;
  END;
END $f$;
-- the real services' addresses, as their browsers give them
CREATE TEMP TABLE real_address (a text);
INSERT INTO real_address VALUES ('https://fcm.googleapis.com/fcm/send/abc:APA91'), ('https://fcm.googleapis.com/wp/abc'),
  ('https://updates.push.services.mozilla.com/wpush/v2/gAAAA'), ('https://updates.push.services.mozilla.com:443/wpush/v1/gAAAA'),
  ('https://web.push.apple.com/QOw9'), ('https://wns2-db5p.notify.windows.com/w/?token=BQYA');
-- everything else, the look-alikes first
CREATE TEMP TABLE other_address (a text);
INSERT INTO other_address VALUES ('https://fcm.googleapis.com.evil.example/x'), ('https://fcm.googleapis.com@evil.example/x'),
  ('https://evil.example/https://fcm.googleapis.com/x'), ('https://evil.example/?u=https://fcm.googleapis.com/'), ('https://xfcm.googleapis.com/x'),
  ('https://xpush.apple.com/x'), ('https://notify.windows.com.evil.example/x'), ('https://fcm.googleapis.com:8080/x'), ('https://fcm.googleapis.com'),
  ('http://fcm.googleapis.com/fcm/send/x'), ('ftp://fcm.googleapis.com/x'), ('https://169.254.169.254/latest/meta-data'), ('https://localhost/x'),
  (' https://fcm.googleapis.com/x'), (E'https://evil.example/\nhttps://fcm.googleapis.com/x'), ('https://fcm.googleapis.com\@evil.example/x'), ('x');

-- PA01 a customer and a staff member turn notifications on in each real browser
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.save_push_subscription(%L, ''k'', ''a'', ''en'', ''customer'')', a), 'PA01 allowed: ' || a) FROM real_address;
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.save_push_subscription(%L, ''k'', ''a'', ''ar'', ''staff'')', a || '-s'), 'PA01 allowed for staff: ' || a) FROM real_address;

-- PA02 any other address is refused, with the words "this browser cannot get notifications", and nothing is saved
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.save_push_subscription(%L, ''k'', ''a'', ''en'', ''customer'')', a), 'PUSH_UNSUPPORTED',
  'PA02 refused for a customer: ' || a) FROM other_address;
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.save_push_subscription(%L, ''k'', ''a'', ''en'', ''staff'')', a), 'PUSH_UNSUPPORTED',
  'PA02 refused for staff: ' || a) FROM other_address;

-- PA03 the tables refuse it too, written past every function (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct(format($$INSERT INTO public.customer_push_subscription (id_customer, endpoint, p256dh, auth_secret, language)
  VALUES (%L, 'https://evil.example/x', 'k', 'a', 'en')$$, atk.c(5))), '23514 customer_push_subscription_address_check', 'PA03 the customers'' table');
SELECT is(pg_temp.direct($$INSERT INTO public.staff_push_subscription (id_business, id_staff, endpoint, p256dh, auth_secret, language)
  VALUES (901, 5003, 'https://evil.example/x', 'k', 'a', 'en')$$), '23514 staff_push_subscription_address_check', 'PA03 the staff''s table');
SELECT is(pg_temp.direct($$INSERT INTO public.admin_push_subscription (id_admin_user, endpoint, p256dh, auth_secret, language)
  SELECT id, 'https://evil.example/x', 'k', 'a', 'en' FROM public.admin_user LIMIT 1$$), '23514 admin_push_subscription_address_check', 'PA03 the admins'' table');

-- PA04 at most 10 devices a customer: the newest stay, the oldest go; nobody else's are touched
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c1', 'k', 'a', 'en', 'customer')$$, 'PA04 setup: c1''s phone');
SELECT is((SELECT count(*) FROM generate_series(1, 12) n WHERE atk.run(atk.cust(atk.c(5)),
  format('SELECT public.save_push_subscription(''https://fcm.googleapis.com/fcm/send/many-%s'', ''k'', ''a'', ''en'', ''customer'')', n)) = 'ok'), 12::bigint,
  'PA04 the 11th and 12th device are accepted, never refused');
SELECT is((SELECT count(*) FROM public.customer_push_subscription WHERE id_customer = atk.c(5)), 10::bigint, 'PA04 ten are kept');
SELECT is((SELECT string_agg(split_part(endpoint, 'many-', 2), ',' ORDER BY id) FROM public.customer_push_subscription WHERE id_customer = atk.c(5)),
  '3,4,5,6,7,8,9,10,11,12', 'PA04 the newest ten');
SELECT is((SELECT count(*) FROM public.customer_push_subscription WHERE id_customer = atk.c(1)), 1::bigint, 'PA04 c1''s phone is untouched');
-- the oldest device kept, saved again (each sign-in does): it stays, and so do the others
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/many-3', 'k', 'a', 'ku', 'customer')$$, 'PA04 device 3 saved again');
SELECT is((SELECT count(*) || '/' || count(*) FILTER (WHERE endpoint LIKE '%many-3' AND language = 'ku') FROM public.customer_push_subscription
            WHERE id_customer = atk.c(5)), '10/1', 'PA04 still ten, device 3 among them');
-- c1's phone is now c5's (a shared device): it moves, and takes the oldest one's place
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c1', 'k', 'a', 'en', 'customer')$$, 'PA04 c5 signs in on c1''s phone');
SELECT is((SELECT count(*) || '/' || count(*) FILTER (WHERE endpoint LIKE '%/c1') FROM public.customer_push_subscription WHERE id_customer = atk.c(5)), '10/1',
  'PA04 ten, that phone among them');

-- PA05 the same for a staff member; another business's staff member with the same number is untouched
SELECT atk.allowed(atk.staff(902, 5003), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/other', 'k', 'a', 'en', 'staff')$$, 'PA05 setup: 902''s 5003');
SELECT is((SELECT count(*) FROM generate_series(1, 12) n WHERE atk.run(atk.staff(901, 5003),
  format('SELECT public.save_push_subscription(''https://fcm.googleapis.com/fcm/send/tablet-%s'', ''k'', ''a'', ''en'', ''staff'')', n)) = 'ok'), 12::bigint, 'PA05 twelve tablets');
SELECT is((SELECT string_agg(split_part(endpoint, 'tablet-', 2), ',' ORDER BY id) FROM public.staff_push_subscription WHERE id_business = 901 AND id_staff = 5003),
  '3,4,5,6,7,8,9,10,11,12', 'PA05 the newest ten are kept');
SELECT is((SELECT count(*) FROM public.staff_push_subscription WHERE id_business = 902 AND id_staff = 5003), 1::bigint, 'PA05 902''s tablet is untouched');

-- PA06 GUARD: every table that keeps a push address holds the rule, a future one too
SELECT is((SELECT string_agg(c.relname, ', ') FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
            AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'endpoint' AND NOT a.attisdropped)
            AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid = c.oid AND k.contype = 'c' AND pg_get_constraintdef(k.oid) ~ 'fn_push_address_ok')), NULL,
  'PA06 GUARD every table with a push address checks it');
SELECT ok(NOT has_function_privilege(r, 'public.fn_push_address_ok(text)', 'EXECUTE'), 'PA06 ' || r || ' may not call the check itself')
  FROM unnest(ARRAY['authenticated', 'anon']) r;

SELECT * FROM finish();
ROLLBACK;

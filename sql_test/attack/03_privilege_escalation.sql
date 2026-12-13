-- sql_test/attack/03_privilege_escalation.sql — category C: no login gets more than it was given.
-- The plain "staff without the permission" case for every function is in 00_permission_matrix.sql; this file
-- covers what the matrix cannot: granting, the owner's row, suspended and removed staff, closed businesses,
-- the token hook, replaced servers and the internal sale functions.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

SELECT (SELECT id FROM public.access_list WHERE code = 'view_reports') AS p_reports,
       (SELECT id FROM public.access_list WHERE code = 'take_orders') AS p_orders,
       (SELECT id FROM public.access_list WHERE code = 'grant_permissions') AS p_grant,
       (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin) AS owner901 \gset

-- C02: a granter can only pass on what they hold
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_staff_permission(5001, %s, true)', :p_grant), 'C02 setup: the owner lets the waiter grant');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.set_staff_permission(5002, %s, true)', :p_reports), 'PERMISSION_NOT_HELD',
  'C02 the waiter gives view_reports (which they do not hold) to someone else');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.set_staff_permission(5001, %s, true)', :p_reports), 'PERMISSION_NOT_HELD',
  'C02 the waiter gives view_reports to themself');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.set_staff_permission(5002, %s, true)', :p_orders),
  'C02 allowed: the waiter passes on take_orders, which they hold');

-- C03: nobody but the owner touches the owner's row
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.set_staff_permission(%s, %s, false)', :owner901, :p_orders), 'ADMIN_LOCKED',
  'C03 staff with every permission take a permission from the owner');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.update_staff(%s, NULL, NULL, false, NULL)', :owner901), 'NO_PERMISSION',
  'C03 staff with every permission suspend the owner');

-- C04: owner-only functions refuse staff that hold every permission
SELECT atk.refused(atk.staff(901, 5003), f, 'NO_PERMISSION', 'C04 staff with every permission: ' || f) FROM unnest(ARRAY[
  $$SELECT public.add_staff('evil', 'Pass#1234')$$,
  $$SELECT public.update_staff(5002, NULL, NULL, false, NULL)$$,
  $$SELECT public.add_currency('EUR', 'E')$$,
  $$SELECT public.update_currency(5001, NULL, NULL, false)$$,
  $$SELECT public.delete_currency(5001)$$,
  $$SELECT public.set_exchange_rate(5001, 1, 'base_per_unit')$$,
  $$SELECT public.request_mode_switch('hybrid')$$,
  $$SELECT public.approve_local_server(gen_random_uuid())$$,
  $$SELECT public.set_owner_pos_login('boss', 'Pass#1234')$$,
  $$SELECT public.close_business()$$]) f;

-- C05: the owner cannot lock themself out or make a second owner
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, 'boss', 'Pass#1234', false, NULL)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner suspends themself');
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, 'boss', 'Pass#1234', NULL, true)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner removes themself');
-- an owner who signed up by email has no username yet: the real cause comes first, never "a username is 3 to 50 letters" (0238)
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, NULL, NULL, false, NULL)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner with no username yet is suspended');
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, '', NULL, NULL, true)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner with no username yet is removed');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_staff_permission(%s, %s, false)', :owner901, :p_orders), 'ADMIN_LOCKED', 'C05 the owner drops their own permission');
SELECT is(atk.run(atk.owner(901), 'UPDATE public.staff SET is_admin = true WHERE id_business = 901 AND id = 5003'), '42501',
  'C05 a second owner cannot be made by writing the table');

-- C06: a suspended or removed member whose login pass has not expired yet
SELECT atk.refused(atk.staff(901, s), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'STAFF_INACTIVE', 'C06 staff ' || s || ' (suspended/removed) opens a bill')
  FROM unnest(ARRAY[5004, 5005]) s;
SELECT is(atk.q(atk.staff(901, s), 'SELECT count(*) FROM public.reservation'), '0', 'C06 staff ' || s || ' (suspended/removed) read no bill')
  FROM unnest(ARRAY[5004, 5005]) s;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', NULL, false, NULL)$$, 'C06 setup: the owner suspends the waiter');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'STAFF_INACTIVE', 'C06 the waiter''s old pass stops at once');

-- C07: a removed member stays removed
SELECT ok(atk.run(atk.owner(901), $$SELECT public.update_staff(5005, 'removed', NULL, true, false)$$) = 'INVALID_VALUE', 'C07 the owner cannot bring back a removed member');

-- C08: one kind of login never uses another kind's functions
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'NO_PERMISSION', 'C08 a customer opens a staff bill');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.add_contact('0770')$$, 'NO_PERMISSION', 'C08 staff use a customer function');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.apply_sync_batch(''[]'')', 'NO_PERMISSION', 'C08 staff push sync rows');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.apply_sync_batch(''[]'')', 'NO_PERMISSION', 'C08 a customer pushes sync rows');

-- C09, C10: the token hook decides the claims; whatever the event already carries is thrown away. Staff never use
-- Supabase Auth (LOCAL LOGIN RULE): only the owner's email gets staff claims
SELECT is(public.custom_access_token_hook(jsonb_build_object('claims', jsonb_build_object('email', 'x@atk.test',
  'id_business', 901, 'id_staff', 5003, 'login_kind', 'sync'))) -> 'claims' ?| ARRAY['id_business', 'id_staff', 'login_kind'], false,
  'C09 claims sent in by the caller are removed');
SELECT ok(public.custom_access_token_hook(jsonb_build_object('claims', jsonb_build_object('email', e))) #> '{claims,id_staff}' IS NULL,
  'C10 no staff claims for ' || e) FROM unnest(ARRAY['all@atk-rest.invalid', 'ALL@ATK-REST.INVALID', 'waiter@atk-rest.invalid', 'suspended@atk-rest.invalid', 'removed@atk-rest.invalid', 'waiter@atk-nope.invalid',
  'waiter@atk-rest.invalid.evil.com', 'waiter@atk-rest', 'owner901@atk.test.invalid', '%@%.invalid']) e;
SELECT is(public.custom_access_token_hook('{"claims":{"email":"owner901@atk.test"}}') #>> '{claims,id_staff}', :'owner901',
  'C10 allowed: the business email gets the owner');
SELECT is(public.custom_access_token_hook('{"claims":{"email":"OWNER901@ATK.TEST"}}') #>> '{claims,id_business}', '901',
  'C10 the owner''s email is matched without case');
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT ok(public.custom_access_token_hook('{"claims":{"email":"waiter@atk-shop.invalid"}}') #> '{claims,id_staff}' IS NULL
      AND public.custom_access_token_hook('{"claims":{"email":"owner903@atk.test"}}') #> '{claims,id_staff}' IS NULL,
  'C10/C13 a closed business: no claims for staff or owner');
SELECT is(has_function_privilege('authenticated', 'public.custom_access_token_hook(jsonb)', 'EXECUTE'), false, 'C10 logins cannot call the hook');

-- C10b (0186, 0187): EMAIL CODE LOGIN RULE. A login made with a password (only Supabase's own sign-up address can make
-- one) gets nothing: no owner claims, no fresh owner login, no customer
SELECT is(public.custom_access_token_hook('{"claims":{"email":"owner901@atk.test","amr":[{"method":"otp","timestamp":1}]}}') #>> '{claims,id_staff}',
  :'owner901', 'C10b allowed: the owner''s email code login gets the owner');
SELECT ok(public.custom_access_token_hook('{"claims":{"email":"owner901@atk.test","amr":[{"method":"password","timestamp":1}]}}') #> '{claims,id_staff}' IS NULL,
  'C10b a password login with the owner''s email: no claims');
SELECT ok(public.custom_access_token_hook('{"authentication_method":"password","claims":{"email":"owner901@atk.test"}}') #> '{claims,id_business}' IS NULL,
  'C10b a password login (the event''s method): no claims');
SELECT atk.refused(atk.owner_email(901, '0', 'password'), $$SELECT public.request_email_change(gen_random_uuid(), 'new@atk.test')$$,
  'EMAIL_LOGIN_NEEDED', 'C10b a password just typed is no owner email login');
SELECT atk.refused(atk.cust(atk.c(1)) || '{"amr":[{"method":"password","timestamp":1}]}', $$SELECT public.add_contact('0770')$$,
  'NO_PERMISSION', 'C10b a password login is no customer');
SELECT atk.refused(atk.cust(atk.c(1)) || '{"amr":[{"method":"otp","timestamp":1},{"method":"password","timestamp":2}]}',
  $$SELECT public.add_contact('0770')$$, 'NO_PERMISSION', 'C10b a password anywhere in the login''s methods');
SELECT is(atk.run(atk.cust(atk.c(1)) || '{"amr":[{"method":"otp","timestamp":1}]}', $$SELECT public.fn_customer_uid()$$), '42501',
  'C10b fn_customer_uid stays internal');

-- C11: nothing reads user_metadata (a customer can write it freely)
SELECT is((SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ILIKE '%user_metadata%'), 0::bigint,
  'C11 no function reads user_metadata');

-- C13: a closed business refuses every write, from a pass issued before it closed
SELECT atk.refused(atk.staff(903, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'BUSINESS_CLOSED', 'C13 closed business: staff open a bill');
SELECT atk.refused(atk.owner(903), $$SELECT public.record_add_take_money(gen_random_uuid(), 1000, 5000)$$, 'BUSINESS_CLOSED', 'C13 closed business: the owner adds cash');

-- C12: register_business only for a fresh login with a confirmed email, a free and valid slug
INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (atk.c(6), 'c6@atk.test', now()), (atk.c(7), 'c7@atk.test', NULL);
SELECT set_config('request.headers', '{"origin":"https://restaurant.fasolya.com"}', true);
SELECT atk.refused(atk.cust(atk.c(7)), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'EMAIL_NOT_VERIFIED',
  'C12 an email that was never confirmed');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'NO_PERMISSION',
  'C12 a staff login registers another business');
SELECT atk.refused(atk.cust(atk.c(6)), $$SELECT public.register_business('X', 'atk-rest', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'SLUG_TAKEN', 'C12 a taken slug');
SELECT ok(atk.run(atk.cust(atk.c(6)), format($$SELECT public.register_business('X', %L, 'Asia/Baghdad', 'IQD', 'IQD')$$, s)) = 'INVALID_VALUE',
  'C12 a bad or reserved slug: ' || s) FROM unnest(ARRAY['login', 'ab', 'Riva', 'ri va', 'ريڤا', 'x--' || repeat('a', 40), 'riva;drop', 'atk-rest-']) s;
SELECT atk.allowed(atk.cust(atk.c(6)), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'C12 allowed: c6 registers atk-new');
SELECT is((SELECT bt.name FROM public.business b JOIN public.business_type bt ON bt.id = b.id_business_type WHERE b.organization_slug = 'atk-new'),
  'restaurant', 'C12 the type comes from the address, not an input');
SELECT atk.refused(atk.cust(atk.c(6)), $$SELECT public.register_business('Y', 'atk-new2', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'EMAIL_TAKEN',
  'C12 the same email registers a second business');
-- C12 the type's address (0122): https://<type>.fasolya.com, or a developer's http://<type>.localhost; nothing else
INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (atk.c(8), 'c8@atk.test', now());
SELECT ok(atk.run(atk.cust(atk.c(8)), $$SELECT public.register_business('Z', 'atk-new3', 'Asia/Baghdad', 'IQD', 'IQD')$$) = 'INVALID_VALUE',
  'C12 a wrong address: ' || o)
  FROM unnest(ARRAY['http://restaurant.fasolya.com', 'https://restaurant.fasolya.com.evil.example', 'https://evil.example',
                    'https://restaurant.localhost', 'http://restaurant.localhost.evil.example', 'http://localhost:3100',
                    'http://shop.localhost:3100', '']) o,
       LATERAL set_config('request.headers', jsonb_build_object('origin', o)::text, true);
SELECT set_config('request.headers', '{"origin":"http://hotel.localhost:3100"}', true);
SELECT atk.allowed(atk.cust(atk.c(8)), $$SELECT public.register_business('Z', 'atk-new3', 'Asia/Baghdad', 'IQD', 'IQD')$$,
  'C12 allowed: sign-up from a developer''s http://hotel.localhost');
SELECT is((SELECT bt.name FROM public.business b JOIN public.business_type bt ON bt.id = b.id_business_type WHERE b.organization_slug = 'atk-new3'),
  'hotel', 'C12 the type comes from the localhost address too');

-- C14, C15: server logins
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.apply_sync_batch(''[]'')', 'NO_PERMISSION',
  'C14 the print/approval login pushes sync rows');
SELECT atk.refused(atk.server(901, 'sync', 'cccccccc-0000-4000-8000-000000000901'), 'SELECT public.apply_sync_batch(''[]'')', 'SERVER_REPLACED',
  'C15 a replaced server pushes sync rows');
SELECT atk.refused(atk.server(901, 'server', 'cccccccc-0000-4000-8000-000000000901'), 'SELECT public.mark_lines_printed_cloud(ARRAY[1]::bigint[])', 'SERVER_REPLACED',
  'C15 a replaced server marks lines printed');

-- C16: the internal sale functions are not reachable by any login
SELECT is(has_function_privilege('authenticated', p.oid, 'EXECUTE'), false, 'C16 logins cannot call ' || p.proname)
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('approve_online_order', 'fn_place_order_line');
-- C16 GUARD (SEND ORDER RULE, 0107): the only function a login can call that runs the sale logic itself is send_order, which
-- saves all the items of one "Send" in one transaction. A new function that sold one item per call would let the printer print
-- each item alone again; it fails here until someone decides it.
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prosrc LIKE '%fn_place_order_line(%'
              AND has_function_privilege('authenticated', p.oid, 'EXECUTE')),
          'send_order', 'C16 send_order is the only login function that runs the sale logic');

-- C17: password hashes are never readable
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT password_hash FROM public.staff'), '42501', 'C17 staff read password_hash');
SELECT is(atk.run(atk.owner(901), 'SELECT * FROM public.staff'), '42501', 'C17 select=* on staff includes password_hash: refused');

-- C18 (0049, 0050): OWNER EMAIL CHANGE RULE. Business 901's owner email is owner901@atk.test. A request needs the owner's
-- own Supabase login made in the last 10 minutes (an email code); Supabase checks the code from the new inbox
-- and gives the screen a login for the new email, which confirms. Then business.email changes and old-email logins stop.
CREATE FUNCTION pg_temp.fresh(p_b bigint, p_email text, p_age interval DEFAULT '0') RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.owner(p_b) || jsonb_build_object('email', p_email,
        'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now() - p_age)))) $f$;
-- a login Supabase made after checking the code from that inbox (confirmed or not)
CREATE FUNCTION pg_temp.inbox(p_email text, p_confirmed boolean DEFAULT true) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE u uuid;
BEGIN
  -- Supabase allows each email once among its logins (the local test copy does not check it): reuse that login
  SELECT id INTO u FROM auth.users WHERE email = p_email;
  IF u IS NULL THEN
    u := gen_random_uuid();
    INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (u, p_email, CASE WHEN p_confirmed THEN now() END);
  ELSE
    UPDATE auth.users SET email_confirmed_at = CASE WHEN p_confirmed THEN now() END WHERE id = u;
  END IF;
  RETURN jsonb_build_object('sub', u, 'role', 'authenticated', 'email', p_email);
END $f$;
SELECT atk.refused(atk.owner(901), $$SELECT public.request_email_change(gen_random_uuid(), 'new@atk.test')$$, 'EMAIL_LOGIN_NEEDED',
  'C18 a POS login (no email code) asks for an email change');
SELECT atk.refused(pg_temp.fresh(901, 'owner901@atk.test', '20 hours'), $$SELECT public.request_email_change(gen_random_uuid(), 'not an email')$$,
  'INVALID_VALUE', 'C18 an email code from 20 hours ago gets past the login check (0313; refused before): only the bad email is refused');
SELECT atk.refused(atk.staff(901, 5003) || '{"email":"owner901@atk.test","amr":[{"method":"password","timestamp":9999999999}]}',
  $$SELECT public.request_email_change(gen_random_uuid(), 'new@atk.test')$$, 'NO_PERMISSION', 'C18 a staff member with every permission (not the owner)');
SELECT atk.refused(pg_temp.fresh(901, 'owner901@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'not an email')$$, 'INVALID_VALUE', 'C18 not an email');
SELECT atk.refused(pg_temp.fresh(901, 'owner901@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), ' Owner901@ATK.test ')$$, 'INVALID_VALUE',
  'C18 the current email (case and spaces ignored)');
SELECT atk.refused(pg_temp.fresh(901, 'owner901@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'owner902@atk.test')$$, 'EMAIL_TAKEN',
  'C18 another business''s email');
SELECT (atk.val(pg_temp.fresh(901, 'owner901@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'Riva.New@atk.test')$$) ->> 'id') AS req1 \gset
SELECT is((SELECT new_email || '/' || status || '/' || (expires_at BETWEEN now() + interval '59 minutes' AND now() + interval '61 minutes')::text
             FROM public.business_email_change WHERE id = :req1), 'riva.new@atk.test/pending/true', 'C18 allowed: a pending request, lowercased, valid 1 hour');
SELECT (atk.val(pg_temp.fresh(901, 'owner901@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'riva.second@atk.test')$$) ->> 'id') AS req2 \gset
SELECT is((SELECT status::text FROM public.business_email_change WHERE id = :req1), 'expired', 'C18 a newer request expires the older one');
SELECT atk.refused(pg_temp.inbox('riva.new@atk.test'), format('SELECT public.confirm_email_change(%s)', :req1), 'CHANGE_NOT_PENDING', 'C18 confirm the replaced request');
SELECT atk.refused(pg_temp.inbox('someone.else@atk.test'), format('SELECT public.confirm_email_change(%s)', :req2), 'NOT_FOUND',
  'C18 confirm with a login proven for another email');
SELECT atk.refused(pg_temp.inbox('riva.second@atk.test', false), format('SELECT public.confirm_email_change(%s)', :req2), 'NOT_FOUND',
  'C18 confirm with a login whose email is not confirmed');
SELECT atk.refused(atk.owner(901), format('SELECT public.confirm_email_change(%s)', :req2), 'NOT_FOUND', 'C18 the owner confirms without the new inbox');
SELECT atk.refused(pg_temp.inbox('riva.second@atk.test'), 'SELECT public.confirm_email_change(999999)', 'NOT_FOUND', 'C18 a request that does not exist');
-- expired by time: 902 asks, the hour passes
SELECT (atk.val(pg_temp.fresh(902, 'owner902@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'clinic.new@atk.test')$$) ->> 'id') AS req3 \gset
UPDATE public.business_email_change SET expires_at = now() - interval '1 minute' WHERE id = :req3;
SELECT atk.refused(pg_temp.inbox('clinic.new@atk.test'), format('SELECT public.confirm_email_change(%s)', :req3), 'CHANGE_NOT_PENDING', 'C18 confirm after the hour');
SELECT is((SELECT email FROM public.business WHERE id = 902), 'owner902@atk.test', 'C18 the clinic keeps its email');
-- the right inbox confirms
SELECT pg_temp.inbox('riva.second@atk.test') AS newlogin \gset
SELECT atk.allowed(:'newlogin'::jsonb, format('SELECT public.confirm_email_change(%s)', :req2), 'C18 allowed: confirm with a login proven for the new email');
SELECT is((SELECT email FROM public.business WHERE id = 901) || '/' || (SELECT status || '/' || (verified_at IS NOT NULL) FROM public.business_email_change WHERE id = :req2),
  'riva.second@atk.test/verified/true', 'C18 business.email changed; the request is verified');
SELECT atk.allowed(:'newlogin'::jsonb, format('SELECT public.confirm_email_change(%s)', :req2), 'C18 a "Try again" after success returns success');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND details ->> 'email_change' IN ('requested', 'verified')), 3::bigint,
  'C18 two requests and the confirmation are in the history');
-- old-email logins are logged out at once; the new email and the POS login work
SELECT atk.refused(pg_temp.fresh(901, 'owner901@atk.test'), 'SELECT public.set_my_theme(NULL, ''dark'')', 'LOGIN_AGAIN', 'C18 a login with the old email acts');
SELECT is(atk.q(pg_temp.fresh(901, 'owner901@atk.test'), 'SELECT count(*) FROM public.reservation'), '0', 'C18 a login with the old email reads nothing');
SELECT atk.allowed(pg_temp.fresh(901, 'riva.second@atk.test'), 'SELECT public.set_my_theme(NULL, ''dark'')', 'C18 allowed: the new email acts');
SELECT ok(atk.q(pg_temp.fresh(901, 'riva.second@atk.test'), 'SELECT count(*) FROM public.reservation')::int > 0, 'C18 the new email reads the business');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_my_theme(NULL, ''dark'')', 'C18 allowed: the owner''s POS login is not affected');
SELECT is(public.custom_access_token_hook('{"claims":{"email":"riva.second@atk.test"}}') #>> '{claims,id_business}', '901', 'C18 the new email gets the owner''s claims');
SELECT is(public.custom_access_token_hook('{"claims":{"email":"owner901@atk.test"}}') #>> '{claims,id_business}', NULL, 'C18 the old email gets no claims');
SELECT atk.refused(pg_temp.fresh(902, 'owner902@atk.test'), $$SELECT public.request_email_change(gen_random_uuid(), 'riva.second@atk.test')$$, 'EMAIL_TAKEN',
  'C18 another business asks for the email Riva now uses');
-- GUARDS: no future function may change business.email except confirm_email_change (register_business sets it at sign-up),
-- and every function that reads a staff login from the token goes through fn_staff_login or the RLS helpers, which hold
-- the old-email check; a new function cannot skip either.
SELECT is((SELECT string_agg(proname, ', ' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND (prosrc ~* 'update\s+public\.business\s+set[^;]*\memail\M' OR prosrc ~* 'insert\s+into\s+public\.business\s*\([^)]*\memail\M')
            AND proname NOT IN ('confirm_email_change', 'register_business')), NULL,
          'C18 GUARD only confirm_email_change changes business.email');
SELECT is((SELECT string_agg(proname, ', ' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND prosrc ~ '(jwt\(\)|claims)\s*(->>|->|\?)\s*''id_staff'''
            AND proname NOT IN ('fn_staff_login', 'fn_rls_staff_business', 'fn_rls_staff_business_with', 'fn_customer_uid', 'register_business')
            AND prosrc !~ 'fn_staff_login\('), NULL,
          'C18 GUARD every function reading a staff login checks it through fn_staff_login (old emails refused)');
SELECT ok((SELECT bool_and(prosrc ~ 'business_email_change') FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('fn_staff_login', 'fn_rls_staff_business', 'fn_rls_staff_business_with')), 'C18 GUARD the login checks still hold the old-email check');

SELECT * FROM finish();
ROLLBACK;

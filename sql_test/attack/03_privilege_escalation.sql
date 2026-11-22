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
  $$SELECT public.add_staff('evil', 'pass1234')$$,
  $$SELECT public.update_staff(5002, NULL, NULL, false, NULL)$$,
  $$SELECT public.add_currency('EUR', 'E', 2)$$,
  $$SELECT public.update_currency(5001, NULL, NULL, NULL, false)$$,
  $$SELECT public.delete_currency(5001)$$,
  $$SELECT public.set_exchange_rate(5001, 1, 'base_per_unit')$$,
  $$SELECT public.request_mode_switch('hybrid')$$,
  $$SELECT public.approve_local_server(gen_random_uuid())$$,
  $$SELECT public.set_owner_pos_login('boss', 'pass1234')$$,
  $$SELECT public.close_business()$$]) f;

-- C05: the owner cannot lock themself out or make a second owner
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, 'boss', 'pass1234', false, NULL)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner suspends themself');
SELECT atk.refused(atk.owner(901), format($$SELECT public.update_staff(%s, 'boss', 'pass1234', NULL, true)$$, :owner901), 'ADMIN_LOCKED', 'C05 the owner removes themself');
SELECT atk.refused(atk.owner(901), format('SELECT public.set_staff_permission(%s, %s, false)', :owner901, :p_orders), 'ADMIN_LOCKED', 'C05 the owner drops their own permission');
SELECT is(atk.run(atk.owner(901), 'UPDATE public.staff SET is_admin = true WHERE id_business = 901 AND id = 5003'), '42501',
  'C05 a second owner cannot be made by writing the table');

-- C06: a suspended or removed member whose login pass has not expired yet
SELECT atk.refused(atk.staff(901, s), $$SELECT public.open_bill(NULL, 'takeaway')$$, 'STAFF_INACTIVE', 'C06 staff ' || s || ' (suspended/removed) opens a bill')
  FROM unnest(ARRAY[5004, 5005]) s;
SELECT is(atk.q(atk.staff(901, s), 'SELECT count(*) FROM public.reservation'), '0', 'C06 staff ' || s || ' (suspended/removed) read no bill')
  FROM unnest(ARRAY[5004, 5005]) s;
SELECT atk.allowed(atk.owner(901), $$SELECT public.update_staff(5001, 'waiter', NULL, false, NULL)$$, 'C06 setup: the owner suspends the waiter');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.open_bill(NULL, 'takeaway')$$, 'STAFF_INACTIVE', 'C06 the waiter''s old pass stops at once');

-- C07: a removed member stays removed
SELECT ok(atk.run(atk.owner(901), $$SELECT public.update_staff(5005, 'removed', NULL, true, false)$$) = 'INVALID_VALUE', 'C07 the owner cannot bring back a removed member');

-- C08: one kind of login never uses another kind's functions
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.open_bill(NULL, 'takeaway')$$, 'NO_PERMISSION', 'C08 a customer opens a staff bill');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.add_contact('0770')$$, 'NO_PERMISSION', 'C08 staff use a customer function');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.apply_sync_batch(''[]'')', 'NO_PERMISSION', 'C08 staff push sync rows');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.apply_sync_batch(''[]'')', 'NO_PERMISSION', 'C08 a customer pushes sync rows');

-- C09, C10: the token hook decides the claims; whatever the event already carries is thrown away
SELECT is(public.custom_access_token_hook(jsonb_build_object('claims', jsonb_build_object('email', 'x@atk.test',
  'id_business', 901, 'id_staff', 5003, 'login_kind', 'sync'))) -> 'claims' ?| ARRAY['id_business', 'id_staff', 'login_kind'], false,
  'C09 claims sent in by the caller are removed');
SELECT is(public.custom_access_token_hook('{"claims":{"email":"all@atk-rest.invalid"}}') #>> '{claims,id_staff}', '5003',
  'C10 allowed: all@atk-rest.invalid gets staff 5003 of 901');
SELECT is(public.custom_access_token_hook('{"claims":{"email":"ALL@ATK-REST.INVALID"}}') #>> '{claims,id_business}', '901',
  'C10 the address is matched without case');
SELECT ok(public.custom_access_token_hook(jsonb_build_object('claims', jsonb_build_object('email', e))) #> '{claims,id_staff}' IS NULL,
  'C10 no staff claims for ' || e) FROM unnest(ARRAY['suspended@atk-rest.invalid', 'removed@atk-rest.invalid', 'waiter@atk-nope.invalid',
  'waiter@atk-rest.invalid.evil.com', 'waiter@atk-rest', 'owner901@atk.test.invalid', '%@%.invalid']) e;
SELECT is(public.custom_access_token_hook('{"claims":{"email":"owner901@atk.test"}}') #>> '{claims,id_staff}', :'owner901',
  'C10 allowed: the business email gets the owner');
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT ok(public.custom_access_token_hook('{"claims":{"email":"waiter@atk-shop.invalid"}}') #> '{claims,id_staff}' IS NULL
      AND public.custom_access_token_hook('{"claims":{"email":"owner903@atk.test"}}') #> '{claims,id_staff}' IS NULL,
  'C10/C13 a closed business: no claims for staff or owner');
SELECT is(has_function_privilege('authenticated', 'public.custom_access_token_hook(jsonb)', 'EXECUTE'), false, 'C10 logins cannot call the hook');

-- C11: nothing reads user_metadata (a customer can write it freely)
SELECT is((SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND prosrc ILIKE '%user_metadata%'), 0::bigint,
  'C11 no function reads user_metadata');

-- C13: a closed business refuses every write, from a pass issued before it closed
SELECT atk.refused(atk.staff(903, 5003), $$SELECT public.open_bill(NULL, 'takeaway')$$, 'BUSINESS_CLOSED', 'C13 closed business: staff open a bill');
SELECT atk.refused(atk.owner(903), $$SELECT public.record_add_take_money(gen_random_uuid(), 1000, 5000)$$, 'BUSINESS_CLOSED', 'C13 closed business: the owner adds cash');

-- C12: register_business only for a fresh login with a confirmed email, a free and valid slug
INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (atk.c(6), 'c6@atk.test', now()), (atk.c(7), 'c7@atk.test', NULL);
SELECT set_config('request.headers', '{"origin":"https://restaurant.fasolya.com"}', true);
SELECT atk.refused(atk.cust(atk.c(7)), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'EMAIL_NOT_VERIFIED',
  'C12 an email that was never confirmed');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'NO_PERMISSION',
  'C12 a staff login registers another business');
SELECT atk.refused(atk.cust(atk.c(6)), $$SELECT public.register_business('X', 'atk-rest', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'SLUG_TAKEN', 'C12 a taken slug');
SELECT ok(atk.run(atk.cust(atk.c(6)), format($$SELECT public.register_business('X', %L, 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, s)) = 'INVALID_VALUE',
  'C12 a bad or reserved slug: ' || s) FROM unnest(ARRAY['login', 'ab', 'Riva', 'ri va', 'ريڤا', 'x--' || repeat('a', 40), 'riva;drop', 'atk-rest-']) s;
SELECT atk.allowed(atk.cust(atk.c(6)), $$SELECT public.register_business('X', 'atk-new', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'C12 allowed: c6 registers atk-new');
SELECT is((SELECT bt.name FROM public.business b JOIN public.business_type bt ON bt.id = b.id_business_type WHERE b.organization_slug = 'atk-new'),
  'restaurant', 'C12 the type comes from the address, not an input');
SELECT atk.refused(atk.cust(atk.c(6)), $$SELECT public.register_business('Y', 'atk-new2', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'EMAIL_TAKEN',
  'C12 the same email registers a second business');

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

-- C17: password hashes are never readable
SELECT is(atk.run(atk.staff(901, 5003), 'SELECT password_hash FROM public.staff'), '42501', 'C17 staff read password_hash');
SELECT is(atk.run(atk.owner(901), 'SELECT * FROM public.staff'), '42501', 'C17 select=* on staff includes password_hash: refused');

SELECT * FROM finish();
ROLLBACK;

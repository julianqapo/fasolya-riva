-- sql_test/30_settings.sql — settings as Riva's owner and staff: the GRANT LIMIT RULE, owner-only
-- actions, exchange rate typing, product and place rules, photo paths built by the database.
SELECT id AS owner FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
-- owner adds Karim and gives him take_payment and grant_permissions, not corrections (which writes off, 0261)
SELECT (public.add_staff('Karim', 'Karim#2026') ->> 'id')::bigint AS karim \gset
SELECT test.expect_error($$SELECT public.add_staff('karim', 'Karim#9999')$$, 'USERNAME_TAKEN');
SELECT public.set_staff_permission(:karim, (SELECT id FROM public.access_list WHERE code = 'take_payment'), true);
SELECT public.set_staff_permission(:karim, (SELECT id FROM public.access_list WHERE code = 'grant_permissions'), true);
-- exchange rate typed on a USD base would be units_per_base; here base is IQD: 1 USD = 1,320
SELECT public.set_exchange_rate(1001, 1320, 'base_per_unit');
SELECT test.eq((SELECT rate FROM public.exchange_rate WHERE id_business = 1 AND id_currency_from = 1001), 1320::numeric(30,15), 'rate saved as typed');
SELECT test.eq((SELECT count(*) FROM public.exchange_rate_history WHERE id_business = 1), 2::bigint, 'rate history has both rates');
-- photo path built by the database, inside this business's folder
SELECT public.add_product_image(1000, true) ->> 'cloud_path' AS path \gset
SELECT test.eq(:'path' LIKE '1/products/1000/%.webp', true, 'photo path in business 1''s folder');
RESET ROLE;

-- STAFF PASSWORD RULE (0061): 8+ characters, a letter in any language, a number and a special character
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT test.expect_error(format('SELECT public.add_staff(%L, %L)', 'weak' || n, p), 'WEAK_PASSWORD')
  FROM unnest(ARRAY['1234', 'Ab#1234', 'abcdefgh', '12345678', 'abcd1234', 'abcd!@#$', '1234!@#$', '١٢٣٤٥٦٧!',
                    repeat('ر', 40) || '1!']) WITH ORDINALITY x(p, n);
SELECT test.expect_error(format('SELECT public.update_staff(%s, %L, %L, NULL, NULL)', :karim, 'karim', 'pass1234'), 'WEAK_PASSWORD');
SELECT test.eq((SELECT count(*) FROM public.staff WHERE id_business = 1 AND username LIKE 'weak%'), 0::bigint, 'no weak password was saved');
SELECT test.eq((public.add_staff('sara' || n, p) ->> 'id') IS NOT NULL, true, 'strong password accepted: ' || p)
  FROM unnest(ARRAY['Riva#2026', 'ريڤا#2026', 'ܪܝܒܐ!123', 'رێڤا؟١٢٣٤', 'ali.2026 x', repeat('a', 69) || '1!']) WITH ORDINALITY x(p, n);
RESET ROLE;

-- LOGIN TRY LIMIT RULE (0061): the login server checks POS logins with check_staff_password as fasolya_login
SET ROLE fasolya_login;
SELECT test.eq(public.check_staff_password('riva', 'Karim', 'Karim#2026', '10.0.0.5') ->> 'id_staff', :'karim', 'right password: Karim logs in (capitals and spaces ignored in the names)');
SELECT test.eq(public.check_staff_password('riva', 'karim', 'wrong#2026', '10.0.0.5') ->> 'code', 'WRONG_LOGIN', 'wrong password');
SELECT test.eq(public.check_staff_password('adam', 'karim', 'Karim#2026', '10.0.0.5') ->> 'code', 'WRONG_LOGIN', 'Karim''s password at another business');
SELECT test.eq(public.check_staff_password('nobody', 'ghost', 'x', '10.0.0.5') ->> 'code', 'WRONG_LOGIN', 'a business that does not exist: the same answer');
SELECT public.check_staff_password('riva', 'karim', 'wrong' || n, '10.0.0.6') FROM generate_series(1, 5) n;
SELECT test.eq(public.check_staff_password('riva', 'karim', 'Karim#2026', '10.0.0.6') ->> 'code', 'LOGIN_BLOCKED', '5 wrong tries: this address is blocked, even with the right password');
SELECT test.eq(public.check_staff_password('riva', 'karim', 'Karim#2026', '10.0.0.7') ->> 'ok', 'true', 'Karim on his own device is not blocked');
SELECT test.eq(public.check_staff_password('riva', 'waiter', 'x', '10.0.0.6') ->> 'code', 'WRONG_LOGIN', 'the blocked address may still try another username');
-- 0397, point 7: 20 wrong tries at one username from 4 addresses; a new address is slowed on the shop PC only (attack test 130)
SELECT public.check_staff_password('riva', 'guessed', 'wrong' || n, ('10.0.1.' || (1 + (n - 1) / 5))::inet) FROM generate_series(1, 20) n;
SELECT test.eq(public.check_staff_password('riva', 'guessed', 'x', '10.0.1.9') ->> 'code',
  CASE current_setting('app.origin') WHEN 'local' THEN 'LOGIN_SLOWED' ELSE 'WRONG_LOGIN' END, 'a username guessed from many addresses: slowed on the shop PC only');
RESET ROLE;
UPDATE public.login_attempt SET failed_at = failed_at - interval '16 minutes' WHERE ip = '10.0.0.6';   -- time passes
SET ROLE fasolya_login;
SELECT test.eq(public.check_staff_password('riva', 'karim', 'Karim#2026', '10.0.0.6') ->> 'ok', 'true', 'after 15 minutes the address may log in again');
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM public.login_attempt WHERE ip = '10.0.0.6' AND username = 'karim' AND NOT succeeded), 0::bigint, 'a right login clears that address''s wrong tries for it');
SELECT test.eq((SELECT count(*) FROM public.login_attempt WHERE ip = '10.0.0.6' AND username = 'waiter'), 1::bigint, '...and keeps the ones for other usernames');
UPDATE public.login_attempt SET failed_at = now() - interval '25 hours';
SELECT test.eq(public.cleanup_login_attempts() > 0, true, 'the nightly cleanup deletes rows older than 24 hours');
SELECT test.eq((SELECT count(*) FROM public.login_attempt WHERE NOT succeeded), 0::bigint, 'no wrong try older than 24 hours is kept');
-- a right login is kept 7 days on a shop PC (it says which tablets the staff use: point 7, 0397), and never on the cloud
SELECT test.eq((SELECT count(*) > 0 FROM public.login_attempt), current_setting('app.origin') = 'local', 'right logins are kept only on a shop PC');
UPDATE public.login_attempt SET failed_at = now() - interval '8 days';
SELECT public.cleanup_login_attempts();
SELECT test.eq((SELECT count(*) FROM public.login_attempt), 0::bigint, 'and no longer than 7 days');
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.check_staff_password('riva', 'karim', 'x', '1.2.3.4')$$, '42501');   -- a login can never call it
SELECT test.expect_error($$SELECT ip FROM public.login_attempt$$, '42501');
RESET ROLE;

-- STAFF TOKEN RULE (0063): a new password logs out every device still logged in with a token from before it
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.update_staff(:karim, 'karim', 'Karim#2027', NULL, NULL);
RESET ROLE;
SELECT set_config('request.jwt.claims', json_build_object('id_business', 1, 'id_staff', :karim, 'sub', gen_random_uuid(),
  'iat', floor(extract(epoch FROM now())) - 3600, 'exp', floor(extract(epoch FROM now())) + 3600)::text, false);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.set_my_theme(NULL, 'dark')$$, 'LOGIN_AGAIN');
SELECT test.eq((SELECT count(*) FROM public.staff), 0::bigint, 'a token from before the password change reads nothing');
RESET ROLE;
SELECT test.login(1, :karim);   -- logged in again after the change
SET ROLE authenticated;
SELECT public.set_my_theme(NULL, 'dark');
SELECT test.eq((SELECT count(*) > 0 FROM public.staff), true, 'logged in again: Karim works and reads as before');
RESET ROLE;

-- Karim (GRANT LIMIT RULE): may give what he holds, never more, never to himself something new
SELECT test.login(1, :karim);
SET ROLE authenticated;
SELECT public.set_staff_permission(1000, (SELECT id FROM public.access_list WHERE code = 'take_payment'), true);
SELECT test.expect_error($$SELECT public.set_staff_permission(1000, (SELECT id FROM public.access_list WHERE code = 'corrections'), true)$$, 'PERMISSION_NOT_HELD');
SELECT test.expect_error($$SELECT public.set_staff_permission($$ || :karim || $$, (SELECT id FROM public.access_list WHERE code = 'corrections'), true)$$, 'PERMISSION_NOT_HELD');
SELECT test.expect_error($$SELECT public.set_staff_permission($$ || :owner || $$, (SELECT id FROM public.access_list WHERE code = 'take_payment'), false)$$, 'ADMIN_LOCKED');
-- owner-only actions refused for staff, whatever they hold
SELECT test.expect_error($$SELECT public.add_staff('omar', 'Omar#2026')$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.update_staff($$ || :owner || $$, 'boss', NULL, false, false)$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.set_exchange_rate(1001, 1, 'base_per_unit')$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.create_product(gen_random_uuid(), 1000, '{"en":"x","ar":"x","syr":"x","ku":"x"}', 'piece')$$, 'NO_PERMISSION');
RESET ROLE;

-- the owner suspends Karim: his very next action is refused, and he reads nothing any more
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.update_staff(:karim, 'karim', NULL, false, false);
SELECT test.expect_error($$SELECT public.update_staff($$ || :owner || $$, 'boss', 'Boss#2026', false, false)$$, 'ADMIN_LOCKED');
RESET ROLE;
SELECT test.login(1, :karim);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'STAFF_INACTIVE');
SELECT test.eq((SELECT count(*) FROM public.reservation), 0::bigint, 'a suspended login reads no bills');
SELECT test.expect_error($$SELECT password_hash FROM public.staff$$, '42501');   -- no login reads password hashes
RESET ROLE;

-- product and place rules, as the owner
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.update_product(1000, 1000, '{"en":"Cola","ar":"","syr":"","ku":""}', 'kg', false, true, false)$$, 'PRODUCT_LOCKED');
SELECT test.expect_error($$SELECT public.set_product_price(1000, -5)$$, 'NEGATIVE_VALUE');
SELECT (public.open_bill(gen_random_uuid(), 1000, 'on_site') ->> 'id_reservation')::bigint AS b5 \gset
SELECT test.expect_error($$SELECT public.update_place(1000, 5, NULL, 'not_available', false)$$, 'PLACE_TAKEN');
-- PLACE NUMBER RULE (0076): no second "table 5"; "5 B" is fine, and may not then become plain "5"
SELECT test.expect_error($$SELECT public.create_place(gen_random_uuid(), 5)$$, 'PLACE_NUMBER_TAKEN');
SELECT (public.create_place(gen_random_uuid(), 5, 'B') ->> 'id')::bigint AS p5b \gset
SELECT test.expect_error($$SELECT public.create_place(gen_random_uuid(), 5, 'b')$$, 'PLACE_NUMBER_TAKEN');
SELECT test.expect_error($$SELECT public.update_place($$ || :p5b || $$, 5, NULL, 'available', false)$$, 'PLACE_NUMBER_TAKEN');
SELECT test.eq((public.update_place(:p5b, 5, 'B', 'available', true) ->> 'id')::bigint, :p5b::bigint, 'removing "5 B" is allowed');
SELECT test.eq((public.create_place(gen_random_uuid(), 5, 'B') ->> 'id') IS NOT NULL, true, 'a removed place''s number is free again');
SELECT test.expect_error($$SELECT public.delete_currency(1001)$$, 'CURRENCY_IN_USE');
RESET ROLE;

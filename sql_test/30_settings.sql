-- sql_test/30_settings.sql — settings as Riva's owner and staff: the GRANT LIMIT RULE, owner-only
-- actions, exchange rate typing, product and place rules, photo paths built by the database.
SELECT id AS owner FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
-- owner adds Karim and gives him take_payment and grant_permissions, not write_off_bill
SELECT (public.add_staff('Karim', '1234') ->> 'id')::bigint AS karim \gset
SELECT test.expect_error($$SELECT public.add_staff('karim', '9999')$$, 'USERNAME_TAKEN');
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

-- Karim (GRANT LIMIT RULE): may give what he holds, never more, never to himself something new
SELECT test.login(1, :karim);
SET ROLE authenticated;
SELECT public.set_staff_permission(1000, (SELECT id FROM public.access_list WHERE code = 'take_payment'), true);
SELECT test.expect_error($$SELECT public.set_staff_permission(1000, (SELECT id FROM public.access_list WHERE code = 'write_off_bill'), true)$$, 'PERMISSION_NOT_HELD');
SELECT test.expect_error($$SELECT public.set_staff_permission($$ || :karim || $$, (SELECT id FROM public.access_list WHERE code = 'write_off_bill'), true)$$, 'PERMISSION_NOT_HELD');
SELECT test.expect_error($$SELECT public.set_staff_permission($$ || :owner || $$, (SELECT id FROM public.access_list WHERE code = 'take_payment'), false)$$, 'ADMIN_LOCKED');
-- owner-only actions refused for staff, whatever they hold
SELECT test.expect_error($$SELECT public.add_staff('omar', '1234')$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.update_staff($$ || :owner || $$, 'boss', NULL, false, false)$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.set_exchange_rate(1001, 1, 'base_per_unit')$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.create_product(gen_random_uuid(), 1000, '{"en":"x","ar":"x","syr":"x","ku":"x"}', 'piece', false)$$, 'NO_PERMISSION');
RESET ROLE;

-- the owner suspends Karim: his very next action is refused, and he reads nothing any more
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.update_staff(:karim, 'karim', NULL, false, false);
SELECT test.expect_error($$SELECT public.update_staff($$ || :owner || $$, 'boss', '1234', false, false)$$, 'ADMIN_LOCKED');
RESET ROLE;
SELECT test.login(1, :karim);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(NULL, 'takeaway')$$, 'STAFF_INACTIVE');
SELECT test.eq((SELECT count(*) FROM public.reservation), 0::bigint, 'a suspended login reads no bills');
SELECT test.expect_error($$SELECT password_hash FROM public.staff$$, '42501');   -- no login reads password hashes
RESET ROLE;

-- product and place rules, as the owner
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.update_product(1000, 1000, '{"en":"Cola","ar":"","syr":"","ku":""}', 'kg', false, true, false)$$, 'PRODUCT_LOCKED');
SELECT test.expect_error($$SELECT public.set_product_price(1000, -5)$$, 'NEGATIVE_VALUE');
SELECT (public.open_bill(1000, 'on_site') ->> 'id_reservation')::bigint AS b5 \gset
SELECT test.expect_error($$SELECT public.update_place(1000, 5, NULL, 'not_available', false)$$, 'PLACE_TAKEN');
SELECT test.expect_error($$SELECT public.delete_currency(1001)$$, 'CURRENCY_IN_USE');
RESET ROLE;

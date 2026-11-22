-- sql_test/50_cloud_customers.sql — the cloud only (skipped on a local database): sign-up from a type's address,
-- a customer joining a table by its QR and ordering from the phone, cloud-mode approval, gift wishes, chat and
-- blocks, what customers and staff may read, and deleting an account.
SELECT current_setting('app.origin') = 'cloud' AS is_cloud \gset
\if :is_cloud
-- a stand-in for Supabase's auth.users (only what register_business reads)
CREATE TABLE IF NOT EXISTS auth.users (id uuid PRIMARY KEY, email text, email_confirmed_at timestamptz);
GRANT SELECT ON auth.users TO fasolya_api;
INSERT INTO auth.users VALUES ('aaaaaaaa-0000-0000-0000-000000000001', 'owner@hotel.io', now()),
                              ('aaaaaaaa-0000-0000-0000-000000000002', 'late@hotel.io', NULL);

-- sign-up on hotel.fasolya.com: the type comes from the address, the email from the confirmed login
SELECT test.customer('aaaaaaaa-0000-0000-0000-000000000001');
SELECT set_config('request.headers', '{"origin": "https://hotel.fasolya.com"}', false);
SET ROLE authenticated;
SELECT (public.register_business('Hotel Nur', 'nur', 'Asia/Baghdad', 'USD', '$', 2) ->> 'id_business')::bigint AS nur \gset
SELECT test.expect_error($$SELECT public.register_business('Hotel Two', 'nur-two', 'Asia/Baghdad', 'USD', '$', 2)$$, 'EMAIL_TAKEN');
SELECT test.expect_error($$SELECT public.register_business('Bad', 'orders', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'INVALID_VALUE');  -- a reserved link name
RESET ROLE;
SELECT test.eq((SELECT t.name FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = :nur), 'hotel'::varchar, 'type from the address');
SELECT test.eq((SELECT sync_type::text FROM public.business WHERE id = :nur), 'cloud', 'every business starts in cloud');
SELECT test.eq((SELECT count(*) FROM public.staff WHERE id_business = :nur AND is_admin), 1::bigint, 'owner row made at sign-up');
SELECT test.customer('aaaaaaaa-0000-0000-0000-000000000002');
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.register_business('Late', 'late', 'Asia/Baghdad', 'IQD', 'IQD', 0)$$, 'EMAIL_NOT_VERIFIED');
RESET ROLE;

-- Sara and Omar have the app; table 5 of Riva is open (bill from 30_settings)
SELECT id AS b5, join_token AS tok FROM public.reservation WHERE id_business = 1 AND id_place = 1000 AND NOT is_discharged \gset
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.register_customer('Sara Ali', 'Sara');
SELECT test.expect_error($$SELECT public.join_reservation(1, $$ || :b5 || $$, gen_random_uuid())$$, 'NOT_FOUND');
SELECT (public.join_reservation(1, :b5, :'tok') ->> 'id_join_table')::bigint AS sara_join \gset
SELECT public.checkout_order(gen_random_uuid(), 1, '[{"id_product": 1001, "quantity": 2}]', 'on_site') ->> 'order_group' AS grp \gset
SELECT test.eq((public.get_my_bill(1) ->> 'id_reservation')::bigint, :b5::bigint, 'Sara sees her own bill');
SELECT test.eq((SELECT count(*) FROM public.reservation), 0::bigint, 'a customer reads no business table directly');
SELECT test.eq((SELECT count(*) FROM public.reservation_order_pending), 2::bigint - 1, 'Sara reads her own waiting order');
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT public.register_customer('Omar', 'Omar');
SELECT test.expect_error($$SELECT public.checkout_order(gen_random_uuid(), 1, '[{"id_product": 1001, "quantity": 1}]', 'on_site')$$, 'NOT_SEATED');
SELECT test.eq((SELECT count(*) FROM public.reservation_order_pending), 0::bigint, 'Omar cannot read Sara''s order');
RESET ROLE;

-- Riva's owner approves Sara's order in the cloud: it lands on table 5's bill
SELECT id AS owner FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.approve_online_order_cloud(:'grp');
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :b5 AND id_customer IS NOT NULL), 1::bigint, 'app line on the bill');
SELECT test.expect_error($$SELECT public.approve_online_order_cloud('$$ || :'grp' || $$')$$, 'ORDER_NOT_PENDING');
SELECT test.eq((SELECT count(*) FROM public.customer WHERE nickname = 'Sara'), 1::bigint, 'staff see a customer who ordered here');
SELECT test.eq((SELECT count(*) FROM public.customer WHERE nickname = 'Omar'), 0::bigint, 'staff do not see a customer who never came');
SELECT (public.create_place(gen_random_uuid(), 9) ->> 'id')::bigint AS p9 \gset
SELECT (public.open_bill(:p9, 'on_site') ->> 'id_reservation')::bigint AS b9 \gset
RESET ROLE;
SELECT join_token AS tok9 FROM public.reservation WHERE id_business = 1 AND id = :b9 \gset
SELECT test.login(2, 1000);
SET ROLE authenticated;
SELECT test.eq((SELECT count(*) FROM public.customer), 0::bigint, 'Adam''s staff see no customer of Riva');
RESET ROLE;

-- Omar sits at table 9; Sara gifts nothing yet; chat: request, accept, message; staff read no chat; then a block
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT (public.join_reservation(1, :b9, :'tok9') ->> 'id_join_table')::bigint AS omar_join \gset
SELECT (public.create_gift_wish(1, 1000) ->> 'id')::bigint AS wish \gset
SELECT test.expect_error($$SELECT public.create_gift_wish(1, 1000)$$, 'WISH_EXISTS');
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT test.eq(jsonb_array_length(public.list_gift_wishes(1)), 1, 'Sara sees Omar''s wish (nickname only)');
SELECT public.gift_wish(1, :wish);
SELECT test.expect_error($$SELECT public.gift_wish(1, $$ || :wish || $$)$$, 'WISH_TAKEN');
SELECT (public.request_chat(1, :omar_join) ->> 'id')::bigint AS chat \gset
SELECT test.expect_error($$SELECT public.send_chat_message(1, $$ || :chat || $$, 'hi')$$, 'NOT_FOUND');
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.cancel_pending_order(1, (SELECT order_group FROM public.reservation_order_pending WHERE id = $$ || :wish || $$))$$, 'WISH_ALREADY_GIFTED');
SELECT public.answer_chat(1, :chat, true);
SELECT public.send_chat_message(1, :chat, 'Thank you for the cola!');
RESET ROLE;
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT test.eq((SELECT count(*) FROM public.customer_chat_message), 0::bigint, 'no business can read a chat');
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT test.eq((SELECT count(*) FROM public.customer_chat_message), 1::bigint, 'Sara reads her chat');
SELECT public.block_customer(1, NULL, :chat);
SELECT test.eq((SELECT count(*) FROM public.customer_chat), 0::bigint, 'block deletes the chat');
SELECT test.expect_error($$SELECT public.request_chat(1, $$ || :omar_join || $$)$$, 'CHAT_UNAVAILABLE');
RESET ROLE;

-- Omar leaves early: his wish (gifted, not approved) is expired; Sara deletes her account
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT public.leave_table(1);
RESET ROLE;
SELECT test.eq((SELECT is_discharged FROM public.join_table WHERE id_business = 1 AND id = :omar_join), true, 'Omar''s join ended');
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.delete_customer_account();
RESET ROLE;
SELECT test.eq((SELECT name IS NULL AND email IS NULL AND nickname IS NULL AND is_deleted FROM public.customer WHERE id = 'bbbbbbbb-0000-0000-0000-00000000000a'), true, 'Sara''s personal data erased');
SELECT test.eq((SELECT count(*) FROM public.customer_block WHERE id_customer_blocker = 'bbbbbbbb-0000-0000-0000-00000000000a'), 0::bigint, 'her blocks removed');
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_customer = 'bbbbbbbb-0000-0000-0000-00000000000a'), 1::bigint, 'her bill line kept');
\endif

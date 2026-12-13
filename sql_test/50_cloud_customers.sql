-- sql_test/50_cloud_customers.sql — the cloud only (skipped on a local database): sign-up from a type's address,
-- a customer joining a table by its QR and ordering from the phone, cloud-mode approval (refused when the price changed
-- after the order, SHOWN PRICE RULE), gift wishes, chat and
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
SELECT (public.register_business('Hotel Nur', 'nur', 'Asia/Baghdad', 'USD', '$') ->> 'id_business')::bigint AS nur \gset
SELECT test.expect_error($$SELECT public.register_business('Hotel Two', 'nur-two', 'Asia/Baghdad', 'USD', '$')$$, 'EMAIL_TAKEN');
SELECT test.expect_error($$SELECT public.register_business('Bad', 'orders', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'INVALID_VALUE');  -- a reserved link name
RESET ROLE;
SELECT test.eq((SELECT t.name FROM public.business b JOIN public.business_type t ON t.id = b.id_business_type WHERE b.id = :nur), 'hotel'::varchar, 'type from the address');
SELECT test.eq((SELECT sync_type::text FROM public.business WHERE id = :nur), 'cloud', 'every business starts in cloud');
SELECT test.eq((SELECT count(*) FROM public.staff WHERE id_business = :nur AND is_admin), 1::bigint, 'owner row made at sign-up');
SELECT test.customer('aaaaaaaa-0000-0000-0000-000000000002');
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.register_business('Late', 'late', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'EMAIL_NOT_VERIFIED');
RESET ROLE;

-- Sara and Omar have the app; table 5 of Riva is open (bill from 30_settings)
SELECT id AS b5, join_token AS tok FROM public.reservation WHERE id_business = 1 AND id_place = 1000 AND NOT is_discharged \gset
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.register_customer('Sara Ali', 'Sara');
SELECT test.expect_error($$SELECT public.join_reservation(1, $$ || :b5 || $$, gen_random_uuid())$$, 'NOT_FOUND');
SELECT (public.join_reservation(1, :b5, :'tok') ->> 'id_join_table')::bigint AS sara_join \gset
-- a note for the kitchen on the dish ("no onions", typed in the app's note window): Sara sees it on her waiting order
SELECT public.checkout_order('cccccccc-0000-4000-8000-000000000001', 1, '[{"id_product": 1001, "quantity": 2, "note": "no onions"}]', 'on_site') ->> 'order_group' AS grp \gset
SELECT test.eq(public.list_my_orders() -> 'waiting' -> 0 ->> 'note', 'no onions', 'Sara sees her note on her waiting order');
-- "Try again" after a lost reply sends the same order: the first answer comes back, nothing saved twice (REQUEST KEY RULE)
SELECT test.eq(public.checkout_order('cccccccc-0000-4000-8000-000000000001', 1, '[{"id_product": 1001, "quantity": 2, "note": "no onions"}]', 'on_site') ->> 'order_group',
  :'grp', 'the same order again gives the first answer');
-- the order changed after the lost reply (another note): refused, so the app says it was already sent and sends nothing more
SELECT test.expect_error($$SELECT public.checkout_order('cccccccc-0000-4000-8000-000000000001', 1, '[{"id_product": 1001, "quantity": 2, "note": "no salt"}]', 'on_site')$$, 'REQUEST_KEY_REUSED');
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
SELECT test.eq((SELECT note FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :b5 AND id_customer IS NOT NULL), 'no onions',
  'Sara''s note reaches the bill line, so the kitchen and the ticket show it');
SELECT test.expect_error($$SELECT public.approve_online_order_cloud('$$ || :'grp' || $$')$$, 'ORDER_NOT_PENDING');
RESET ROLE;
-- SHOWN PRICE RULE (0073, 0074): Sara orders a burger at 15,000; the owner raises it to 16,000 before approving
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.checkout_order(gen_random_uuid(), 1, '[{"id_product": 1001, "quantity": 1}]', 'on_site') ->> 'order_group' AS grp2 \gset
RESET ROLE;
SELECT test.eq((SELECT price_shown FROM public.reservation_order_pending WHERE id_business = 1 AND order_group = :'grp2'), 15000::bigint,
  'the waiting line keeps the price Sara was shown');
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.set_product_price(1001, 16000);
SELECT test.expect_error($$SELECT public.approve_online_order_cloud('$$ || :'grp2' || $$')$$, 'PRICE_CHANGED');
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_customer IS NOT NULL), 1::bigint,
  'nothing new was put on a bill');
SELECT test.eq((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 1 AND order_group = :'grp2'), 'pending',
  'the order still waits, for staff to reject it');
SELECT id AS line2 FROM public.reservation_order_pending WHERE id_business = 1 AND order_group = :'grp2' \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.approve_online_order_cloud(:'grp2', jsonb_build_array(jsonb_build_object('id', :line2, 'reason', 'the price changed')));
RESET ROLE;
SELECT test.eq((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 1 AND id = :line2), 'rejected',
  'staff reject it with a reason; Sara can order again');
-- the table keeps its own price: a row written with another one gets the product's price, and it never changes later
INSERT INTO public.reservation_order_pending (id_business, id_reservation, order_group, order_type, id_product, quantity, id_customer, price_shown)
VALUES (1, :b5, gen_random_uuid(), 'on_site', 1001, 1, 'bbbbbbbb-0000-0000-0000-00000000000a', 1) RETURNING id AS forged, price_shown AS forged_price \gset
SELECT test.eq(:forged_price::bigint, 16000::bigint, 'a direct write cannot save a price of its own');
UPDATE public.reservation_order_pending SET price_shown = 1, status = 'cancelled' WHERE id_business = 1 AND id = :forged;
SELECT test.eq((SELECT price_shown FROM public.reservation_order_pending WHERE id_business = 1 AND id = :forged), 16000::bigint,
  'price_shown never changes after it is saved');
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.set_product_price(1001, 15000);
SELECT test.eq((SELECT count(*) FROM public.customer WHERE nickname = 'Sara'), 1::bigint, 'staff see a customer who ordered here');
SELECT test.eq((SELECT count(*) FROM public.customer WHERE nickname = 'Omar'), 0::bigint, 'staff do not see a customer who never came');
SELECT (public.create_place(gen_random_uuid(), 9) ->> 'id')::bigint AS p9 \gset
SELECT (public.open_bill(gen_random_uuid(), :p9, 'on_site') ->> 'id_reservation')::bigint AS b9 \gset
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
RESET ROLE;
-- SHOWN PRICE RULE: the gifter pays, so the price is the one when Sara gifts it, not when Omar wished
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.set_product_price(1000, 1600);
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.gift_wish(1, :wish);
RESET ROLE;
SELECT test.eq((SELECT price_shown FROM public.reservation_order_pending WHERE id_business = 1 AND id = :wish), 1600::bigint,
  'a gifted wish keeps the price the gifter saw');
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT public.set_product_price(1000, 1500);
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.gift_wish(1, $$ || :wish || $$)$$, 'WISH_TAKEN');
SELECT (public.request_chat(1, :omar_join) ->> 'id')::bigint AS chat \gset
SELECT public.set_chat_key(1, :chat, 'B' || repeat('A', 86) || '=');
SELECT test.expect_error($$SELECT public.send_chat_message(1, $$ || :chat || $$, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, 'NOT_FOUND');
RESET ROLE;
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000b');
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.cancel_pending_order(1, (SELECT order_group FROM public.reservation_order_pending WHERE id = $$ || :wish || $$))$$, 'WISH_ALREADY_GIFTED');
SELECT public.answer_chat(1, :chat, true);
SELECT test.expect_error($$SELECT public.send_chat_message(1, $$ || :chat || $$, 'Thank you for the cola!')$$, 'CHAT_NOT_ENCRYPTED');
SELECT test.expect_error($$SELECT public.send_chat_message(1, $$ || :chat || $$, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, 'CHAT_KEY_MISSING');
SELECT public.set_chat_key(1, :chat, 'B' || repeat('B', 86) || '=');
SELECT public.send_chat_message(1, :chat, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA');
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

-- Sara cancelled while the phone still said waiting. Only she can send it again (0206).
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.checkout_order(gen_random_uuid(), 1, '[{"id_product": 1001, "quantity": 1}]', 'on_site') ->> 'order_group' AS grp3 \gset
SELECT public.cancel_pending_order(1, :'grp3');
RESET ROLE;
SELECT set_config('request.jwt.claims', '', false);
SELECT test.expect_error($$UPDATE public.reservation_order_pending SET status = 'approved' WHERE order_group = '$$ || :'grp3' || $$'$$, 'ORDER_NOT_PENDING');
SELECT test.expect_error($$UPDATE public.reservation_order_pending SET status = 'pending' WHERE order_group = '$$ || :'grp3' || $$'$$, 'NO_PERMISSION');
SELECT test.customer('bbbbbbbb-0000-0000-0000-00000000000a');
SET ROLE authenticated;
SELECT public.restore_cancelled_order(1, :'grp3');
SELECT test.eq((SELECT status FROM public.reservation_order_pending WHERE order_group = :'grp3'), 'pending', 'Sara sent her cancelled order again');
SELECT test.expect_error($$SELECT public.restore_cancelled_order(1, '$$ || :'grp3' || $$')$$, 'ORDER_NOT_PENDING');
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

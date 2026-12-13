-- sql_test/attack/02_customer_ownership.sql — category B: a customer reaches only their own rows (BUSINESS
-- ISOLATION RULE, customer part; CUSTOMER CHAT RULE). Attacker: customer c1 (seated at 901's bill 5000). Victims:
-- c5 (phone 5000, address 5000), c2 (seated at 901's bill 5001). Every refused attack also changes nothing.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- B01: reading another customer's rows
SELECT is(atk.q(atk.cust(atk.c(1)), format('SELECT count(*) FROM public.customer WHERE id <> %L', atk.c(1))), '0', 'B01 c1 reads no other customer row');
SELECT is(atk.q(atk.cust(atk.c(1)), format('SELECT count(*) FROM public.customer_contact WHERE id_customer <> %L', atk.c(1))), '0', 'B01 c1 reads no other customer''s phone');
SELECT is(atk.q(atk.cust(atk.c(1)), format('SELECT count(*) FROM public.customer_location WHERE id_customer <> %L', atk.c(1))), '0', 'B01 c1 reads no other customer''s address');
SELECT is(atk.q(atk.cust(atk.c(1)), format('SELECT count(*) FROM public.join_table WHERE id_customer <> %L', atk.c(1))), '0', 'B01 c1 reads no other customer''s join');
SELECT ok(atk.q(atk.cust(atk.c(1)), format('SELECT count(*) FROM public.%I', t)) IN ('0', '42501'), 'B01 c1 reads nothing of others in ' || t)
  FROM unnest(ARRAY['reservation_order_pending', 'customer_chat', 'customer_chat_message', 'customer_block',
                    'customer_push_subscription', 'staff_push_subscription', 'system_error_log']) t
 WHERE to_regclass('public.' || t) IS NOT NULL;
SELECT is(atk.q(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.customer_contact'), '1', 'B01 allowed: c1 reads their own phone');

-- B02: removing another customer's rows
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.remove_contact(5000)', 'NOT_FOUND', 'B02 c1 removes c5''s phone');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.remove_location(5000)', 'NOT_FOUND', 'B02 c1 removes c5''s address');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.remove_location(5001)', 'B02 allowed: c1 removes their own address');

-- B03: a delivery to another customer's phone and address
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'delivery', 5000, 5000)$$,
  'NOT_FOUND', 'B03 c1 checks out a delivery with c5''s phone and address');

-- B04: joining a bill without its current token
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)', gen_random_uuid()), 'NOT_FOUND',
  'B04 c5 joins bill 5000 with a guessed token');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.join_reservation(902, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'NOT_FOUND',
  'B04 c5 uses 901''s token of bill 5000 on 902''s bill 5000 (same id)');

-- B05: a chat between c1 and c2; c5 (not seated) and c3 (another business) cannot act in it
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'B05 allowed: c1 asks c2 to chat');
SELECT (SELECT id FROM public.customer_chat ORDER BY id DESC LIMIT 1) AS chat \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format($$SELECT public.set_chat_key(901, %s, 'B' || repeat('A', 86) || '=')$$, :chat), 'B05 allowed: c1''s phone puts its key on the request (0298)');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.answer_chat(901, %s, true)', :chat), 'NOT_FOUND', 'B05 c5 (not seated) accepts c1''s request for c2');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_chat(901, %s, true)', :chat), 'NOT_FOUND', 'B05 c1 accepts their own request');
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_chat(901, %s, true)', :chat), 'B05 allowed: c2 accepts');
SELECT atk.allowed(atk.cust(atk.c(2)), format($$SELECT public.set_chat_key(901, %s, 'B' || repeat('B', 86) || '=')$$, :chat), 'B05 allowed: c2''s phone puts its key on it');
SELECT atk.refused(atk.cust(atk.c(3)), format($$SELECT public.set_chat_key(901, %s, 'B' || repeat('C', 86) || '=')$$, :chat), 'NOT_FOUND', 'B05 c3 puts their key on c1 and c2''s chat');
SELECT atk.refused(atk.cust(atk.c(3)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'NOT_FOUND', 'B05 c3 writes in c1 and c2''s chat');
SELECT atk.refused(atk.cust(atk.c(3)), format($$SELECT public.send_chat_message(902, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'CHAT_UNAVAILABLE', 'B05 c3 writes in it under their own business (a clinic: no chat)');
SELECT atk.allowed(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'B05 allowed: c1 writes to c2');
SELECT is(atk.q(atk.cust(atk.c(5)), 'SELECT count(*) FROM public.customer_chat_message'), '0', 'B05 c5 reads none of the messages');

-- B06: gift wishes: no gift to oneself
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.create_gift_wish(901, 5001)', 'B06 allowed: c1 wishes for a dish');
SELECT (SELECT id FROM public.reservation_order_pending ORDER BY id DESC LIMIT 1) AS wish \gset
SELECT ok(atk.run(atk.cust(atk.c(1)), format('SELECT public.gift_wish(901, %s)', :wish)) <> 'ok', 'B06 c1 cannot gift their own wish');
-- B09 (owner's decision 2026-11-22, PERSON PICK RULE's one exception): the wisher and the gifter both read the shared wish row
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.gift_wish(901, %s)', :wish), 'B09 allowed: c2 gifts c1''s wish');
SELECT is(atk.q(atk.cust(atk.c(2)), format('SELECT id_customer::text FROM public.reservation_order_pending WHERE id = %s', :wish)), atk.c(1)::text,
  'B09 the gifter reads the shared wish row (accepted)');
SELECT is(atk.q(atk.cust(atk.c(1)), format('SELECT id_customer_gifter::text FROM public.reservation_order_pending WHERE id = %s', :wish)), atk.c(2)::text,
  'B09 the wisher reads it too (accepted)');
SELECT is(atk.q(atk.cust(atk.c(5)), format('SELECT count(*) FROM public.reservation_order_pending WHERE id = %s', :wish)), '0',
  'B09 nobody else reads it');

-- B07, B08: staff read no chats, and only customers who were at their business
SELECT ok(atk.q(atk.staff(901, 5003), format('SELECT count(*) FROM public.%I', t)) IN ('0', '42501'), 'B07 staff read nothing in ' || t)
  FROM unnest(ARRAY['customer_chat', 'customer_chat_message', 'customer_block']) t;
SELECT is(atk.q(atk.staff(901, 5003), format('SELECT count(*) FROM public.customer WHERE id IN (%L, %L)', atk.c(3), atk.c(5))), '0',
  'B08 restaurant staff read neither the clinic patient c3 nor c5 (never there)');
SELECT is(atk.q(atk.staff(901, 5003), format('SELECT count(*) FROM public.customer WHERE id = %L', atk.c(1))), '1',
  'B08 allowed: restaurant staff read c1, seated at their bill');

-- unblock someone else's block
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.block_customer(901, %s, NULL)', atk.ctx('join_c1')), 'B02 allowed: c2 blocks c1');
SELECT (SELECT id FROM public.customer_block ORDER BY id DESC LIMIT 1) AS blk \gset
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.unblock_customer(%s)', :blk), 'NOT_FOUND', 'B02 c1 lifts the block c2 put on them');

-- cancel another customer's pending order
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'B02 allowed: c5 orders a takeaway');
SELECT (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) ORDER BY id DESC LIMIT 1) AS grp \gset
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.cancel_pending_order(901, %L)', :'grp'), 'ORDER_NOT_PENDING',
  'B02 c1 cancels c5''s order (same answer as "no such order": nothing leaks)');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(901, %L)', :'grp'), 'B02 allowed: c5 cancels their own order');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.restore_cancelled_order(901, %L)', :'grp'), 'NO_PERMISSION',
  'B02 staff cannot send a cancelled order again');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.restore_cancelled_order(901, %L)', :'grp'), 'ORDER_NOT_PENDING',
  'B02 c1 cannot send c5''s cancelled order again');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.restore_cancelled_order(901, %L)', :'grp'), 'B02 allowed: c5 sends their cancelled order again');
SELECT is(atk.q(atk.cust(atk.c(5)), format('SELECT status FROM public.reservation_order_pending WHERE order_group = %L LIMIT 1', :'grp')), 'pending',
  'B02 it waits again');

-- B06 (JOIN CODE RULE, a feature): a shared code works for anyone while the bill is open, the same code all along,
-- and never after the bill closes
SELECT join_token AS tok901 FROM public.reservation WHERE id_business = 901 AND id = 5000 \gset
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)', :'tok901'), 'B06 allowed: a friend joins with the shared code');
SELECT is((SELECT join_token::text FROM public.reservation WHERE id_business = 901 AND id = 5000), :'tok901', 'B06 the code did not change');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash')$$, 'B06 setup: the bill is closed');
SELECT atk.refused(atk.cust(atk.c(4)), format('SELECT public.join_reservation(901, 5000, %L)', :'tok901'), 'NOT_FOUND',
  'B06 the code of a closed bill never works again');

SELECT * FROM finish();
ROLLBACK;

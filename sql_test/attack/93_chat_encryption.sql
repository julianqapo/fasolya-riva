-- sql_test/attack/93_chat_encryption.sql — category E (0298, CHAT ENCRYPTION RULE): a customer chat holds only text locked on
-- the phones. Plain text is refused by the function and by the table; the keys a message was locked for are copied from the
-- chat, never taken from the request; only the two people put a key on their chat. Customers c1 and c2 sit at 901's bills
-- 5000 and 5001; c3 is at 902 (a clinic), c5 is not seated.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

\set k1 'BAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='
\set k2 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB='
\set k3 'BCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC='
\set locked 'p_ciphertext => ''QUJDQUJDQUJDQUJDQUJDQUJD'', p_iv => ''AAAAAAAAAAAAAAAA'''

SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'E00 allowed: c1 asks c2 to chat');
SELECT (SELECT id FROM public.customer_chat WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS chat \gset

-- E01: putting a key on the chat: only the two people, a key of the right shape, at a restaurant
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.set_chat_key(901, %s, %L)', :chat, 'not a key'), 'INVALID_VALUE', 'E01 a key that is not a P-256 point');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.set_chat_key(901, %s, NULL)', :chat), 'INVALID_VALUE', 'E01 no key');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.set_chat_key(901, %s, %L)', :chat, :'k3'), 'NOT_FOUND', 'E01 c5, not in the chat, puts their key on it');
SELECT atk.refused(atk.cust(atk.c(3)), format('SELECT public.set_chat_key(902, %s, %L)', :chat, :'k3'), 'CHAT_UNAVAILABLE', 'E01 under a clinic');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.set_chat_key(901, %s, %L)', :chat, :'k1'), 'E01 allowed: c1''s phone puts its key on the request');
SELECT is((SELECT requester_key FROM public.customer_chat WHERE id_business = 901 AND id = :chat), :'k1', 'E01 saved as c1''s key');
SELECT is((SELECT receiver_key FROM public.customer_chat WHERE id_business = 901 AND id = :chat), NULL, 'E01 c2''s side untouched');

-- E02: sending before both phones have a key, and before the chat is accepted
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.send_chat_message(901, %s, %s)', :chat, :'locked'), 'NOT_FOUND', 'E02 sends before c2 accepted');
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.answer_chat(901, %s, true)', :chat), 'E02 allowed: c2 accepts');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.send_chat_message(901, %s, %s)', :chat, :'locked'), 'CHAT_KEY_MISSING', 'E02 sends before c2''s phone has a key');
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.set_chat_key(901, %s, %L)', :chat, :'k2'), 'E02 allowed: c2''s phone puts its key on it');

-- E03: plain text and broken locked text are refused
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, 'hi')$$, :chat), 'CHAT_NOT_ENCRYPTED', 'E03 plain text (an older app)');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, 'hi', 'QUJDQUJDQUJDQUJDQUJDQUJD', 'AAAAAAAAAAAAAAAA')$$, :chat), 'CHAT_NOT_ENCRYPTED', 'E03 plain text beside a locked one');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'hello there, plain text!', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'INVALID_VALUE', 'E03 readable text in the locked field');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJD', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'INVALID_VALUE', 'E03 too short to be locked (no AES-GCM tag)');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => %L, p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat, repeat('QUJD', 1401)), 'INVALID_VALUE', 'E03 longer than 1,000 characters of text');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJDQ', p_iv => 'AAAAAAAAAAAAAAAA')$$, :chat), 'INVALID_VALUE', 'E03 not whole base64');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD', p_iv => 'AAAA')$$, :chat), 'INVALID_VALUE', 'E03 an iv that is not 12 bytes');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.send_chat_message(901, %s, p_ciphertext => 'QUJDQUJDQUJDQUJDQUJDQUJD')$$, :chat), 'INVALID_VALUE', 'E03 no iv');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.send_chat_message(901, %s, %s)', :chat, :'locked'), 'NOT_FOUND', 'E03 c5 writes in c1 and c2''s chat');

-- E04: a locked message: saved with no text, and the two keys copied from the chat itself
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.send_chat_message(901, %s, %s)', :chat, :'locked'), 'E04 allowed: c1 sends a locked message');
SELECT is((SELECT body FROM public.customer_chat_message WHERE id_business = 901 AND id_customer_chat = :chat ORDER BY id DESC LIMIT 1), NULL, 'E04 no readable text is saved');
SELECT is((SELECT sender_key || '|' || receiver_key FROM public.customer_chat_message WHERE id_business = 901 AND id_customer_chat = :chat ORDER BY id DESC LIMIT 1),
  :'k1' || '|' || :'k2', 'E04 locked for c1''s and c2''s phones, as the chat says');

-- E05: c1 opens the chat on another phone: its key replaces the old one; the next message is locked for the new phone
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.set_chat_key(901, %s, %L)', :chat, :'k3'), 'E05 allowed: c1''s other phone puts its key on the chat');
SELECT atk.allowed(atk.cust(atk.c(2)), format('SELECT public.send_chat_message(901, %s, %s)', :chat, :'locked'), 'E05 allowed: c2 answers');
SELECT is((SELECT sender_key || '|' || receiver_key FROM public.customer_chat_message WHERE id_business = 901 AND id_customer_chat = :chat ORDER BY id DESC LIMIT 1),
  :'k2' || '|' || :'k3', 'E05 the answer is for c1''s new phone');

-- E06: the table refuses plain text and wrong keys even past the functions (DATABASE IS THE GATE)
SELECT throws_ok(format($$INSERT INTO public.customer_chat_message (id_business, id_customer_chat, id_customer_sender, body) VALUES (901, %s, %L, 'hi')$$, :chat, atk.c(1)),
  '23514', NULL, 'E06 a plain message written straight into the table');
SELECT throws_ok(format($$INSERT INTO public.customer_chat_message (id_business, id_customer_chat, id_customer_sender, ciphertext, iv, sender_key, receiver_key)
  VALUES (901, %s, %L, 'QUJDQUJDQUJDQUJDQUJDQUJD', 'AAAAAAAAAAAAAAAA', 'x', 'y')$$, :chat, atk.c(1)), '23514', NULL, 'E06 a message with no real keys');
SELECT throws_ok(format($$UPDATE public.customer_chat SET receiver_key = 'not a key' WHERE id_business = 901 AND id = %s$$, :chat), '23514', NULL, 'E06 a broken key written straight into the chat');
SELECT is(atk.q(atk.cust(atk.c(1)), format($$UPDATE public.customer_chat SET receiver_key = %L WHERE id = %s$$, :'k1', :chat)), '42501', 'E06 c1 swaps c2''s key directly: no write right');

SELECT * FROM finish();
ROLLBACK;

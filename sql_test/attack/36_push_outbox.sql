-- sql_test/attack/36_push_outbox.sql — category N30, PUSH RULE (0150): the one queue of push notifications. Each event
-- of CLAUDE.md section 8 queues once; the sender gets exactly the devices of who handles that event; two sender runs never
-- take the same row; a row is marked sent once; a device the push service says is gone is forgotten; a late synced step
-- queues nothing; no login reads, writes or runs any of it. 0402: a row with a device to try later is not marked sent; the
-- devices that have it are noted (push_later) and only the others come again. 0404: a row says whether it was taken before.
-- Seed: 901's owner, staff 5001 'waiter' (take_payment, not online_orders), 5002 'nobody', 5003 'all'; c1 sits at 901's
-- bill 5000; c5 sits nowhere.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the cloud's own connection, as the push sender uses it (never a login)
CREATE TEMP TABLE sender AS SELECT jsonb_build_object('role', current_user) AS c;
GRANT SELECT ON sender TO PUBLIC;

-- devices: the owner, 'all', the waiter and 'nobody' at 901, 'all' at 902, and c5's phone
SELECT atk.allowed(x.who, format($$SELECT public.save_push_subscription(%L, 'key', 'secret', %L, 'staff')$$, x.ep, x.lang), 'N30 setup: ' || x.ep || ' turns push on')
  FROM (VALUES (atk.owner(901), 'https://fcm.googleapis.com/fcm/send/owner', 'en'), (atk.staff(901, 5003), 'https://fcm.googleapis.com/fcm/send/all', 'ar'),
               (atk.staff(901, 5001), 'https://fcm.googleapis.com/fcm/send/waiter', 'ku'), (atk.staff(901, 5002), 'https://fcm.googleapis.com/fcm/send/nobody', 'en'),
               (atk.staff(902, 5003), 'https://fcm.googleapis.com/fcm/send/other-business', 'en')) x(who, ep, lang);
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c5', 'key', 'secret', 'syr', 'customer')$$, 'N30 setup: c5 turns push on');

-- nobody but the cloud's own jobs reads, writes or runs the queue
SELECT is(has_table_privilege('authenticated', 'public.push_outbox', 'SELECT'), false, 'N30 no login reads the queue');
SELECT is(atk.run(atk.owner(901), $$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'online_order', 'x', 'staff')$$),
  '42501', 'N30 a login writes a notification into the queue');
SELECT ok(NOT has_function_privilege('authenticated', f, 'EXECUTE') AND NOT has_function_privilege('anon', f, 'EXECUTE'), 'N30 no login runs ' || f)
  FROM unnest(ARRAY['public.push_batch(integer)', 'public.push_done(bigint,bigint,text[])', 'public.push_later(bigint,bigint,text[],text[])',
                    'public.fn_queue_paid_time_reminders()', 'public.wake_push_sender()']) f;
SELECT is(atk.run(atk.owner(901), 'SELECT public.push_batch(10)'), '42501', 'N30 the owner takes the queue''s notifications');
SELECT is(atk.run(atk.owner(901), $$SELECT public.push_later(901, 1, ARRAY['x'], NULL)$$), '42501', 'N30 the owner notes a device on a notification');

-- a new online order: one notification per checkout, however many lines, and once on "Try again"
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000001', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":2}]', 'takeaway', 5000, NULL)$$, 'N30 setup: c5 orders two dishes to take away');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000001', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":2}]', 'takeaway', 5000, NULL)$$, 'N30 the same checkout sent again');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'online_order')::int, 1, 'N30 one notification for the order');

-- the sender takes it with the devices of the owner and those who handle online orders, never the waiter, nobody or another business
SELECT atk.val((SELECT c FROM sender), 'SELECT public.push_batch(10)') AS batch \gset
SELECT is((SELECT string_agg(d ->> 'endpoint', ',' ORDER BY d ->> 'endpoint') FROM jsonb_array_elements(:'batch'::jsonb) r, jsonb_array_elements(r -> 'devices') d
            WHERE r ->> 'event' = 'online_order' AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/all,https://fcm.googleapis.com/fcm/send/owner', 'N30 the owner and online_orders, no one else');
SELECT is((SELECT r -> 'data' ->> 'order_type' FROM jsonb_array_elements(:'batch'::jsonb) r WHERE r ->> 'event' = 'online_order' AND (r ->> 'id_business')::bigint = 901), 'takeaway', 'N30 with its kind');
SELECT is((SELECT (r -> 'data' ->> 'lines')::int FROM jsonb_array_elements(:'batch'::jsonb) r WHERE r ->> 'event' = 'online_order' AND (r ->> 'id_business')::bigint = 901), 2, 'N30 and its lines');
SELECT is((SELECT d ->> 'language' FROM jsonb_array_elements(:'batch'::jsonb) r, jsonb_array_elements(r -> 'devices') d
            WHERE d ->> 'endpoint' = 'https://fcm.googleapis.com/fcm/send/all'), 'ar', 'N30 each device in its own language');
SELECT is(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(10)'), '[]'::jsonb, 'N30 a second sender run at the same moment takes nothing');

-- marked sent once; a device the push service says is gone is forgotten
SELECT (SELECT id FROM public.push_outbox WHERE id_business = 901 AND event = 'online_order') AS n1 \gset
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_done(901, %s, ARRAY['https://fcm.googleapis.com/fcm/send/nobody']))$$, :n1)), 'true'::jsonb, 'N30 marked sent');
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_done(901, %s, NULL))$$, :n1)), 'false'::jsonb, 'N30 marked a second time: no');
SELECT is((SELECT count(*) FROM public.staff_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/nobody')::int, 0, 'N30 the gone device is forgotten');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE sent_at IS NULL AND id = :n1)::int, 0, 'N30 the row stays sent');
SELECT is(atk.run((SELECT c FROM sender), $$SELECT public.push_done(901, 999999, NULL)$$), 'ok', 'N30 a row never claimed is not marked');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id = 999999)::int, 0, 'N30 (and does not exist)');

-- bad inputs
SELECT is(atk.run((SELECT c FROM sender), q), 'INVALID_VALUE', 'N30 refused: ' || q) FROM unnest(ARRAY[
  'SELECT public.push_batch(0)', 'SELECT public.push_batch(101)', 'SELECT public.push_batch(NULL)',
  'SELECT public.push_done(NULL, 1, NULL)', 'SELECT public.push_done(901, NULL, NULL)',
  'SELECT public.push_done(901, 1, (SELECT array_agg(''x'' || g) FROM generate_series(1, 501) g))']) q;

-- the order is approved and made: "ready" to c5 and to staff; a cancel tells only the customer
SELECT (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) LIMIT 1) AS grp \gset
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'grp'), 'N30 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS trk \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$, :trk), 'N30 setup: the kitchen marks it done');
SELECT is((SELECT string_agg(audience, ',' ORDER BY audience) FROM public.push_outbox WHERE id_business = 901 AND event = 'order_done'),
  'customer,staff', 'N30 ready: the customer and staff');
SELECT atk.val((SELECT c FROM sender), 'SELECT public.push_batch(10)') AS batch2 \gset
SELECT is((SELECT string_agg(d ->> 'endpoint', ',') FROM jsonb_array_elements(:'batch2'::jsonb) r, jsonb_array_elements(r -> 'devices') d
            WHERE r ->> 'event' = 'order_done' AND r ->> 'audience' = 'customer' AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/c5', 'N30 the customer''s own phone only');
SELECT is((SELECT r -> 'data' ->> 'business' FROM jsonb_array_elements(:'batch2'::jsonb) r WHERE r ->> 'event' = 'order_done' AND (r ->> 'id_business')::bigint = 901 LIMIT 1),
  (SELECT name FROM public.business WHERE id = 901)::text, 'N30 with the business''s name');

SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000002', 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'N30 setup: a second order');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.approve_online_order_cloud(''' ||
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND status = 'pending' LIMIT 1) || ''')', 'N30 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS trk2 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'the grill broke', false)$$, :trk2), 'N30 setup: staff cancel it');
SELECT is((SELECT string_agg(audience, ',') FROM public.push_outbox WHERE id_business = 901 AND event = 'order_cancelled'), 'customer', 'N30 cancelled: only the customer');

-- PUSH RULE point 4: a step that reaches the cloud more than 30 minutes after it happened queues nothing
INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason, created_at)
  VALUES (901, :trk, 'cancelled', 'synced late', now() - interval '2 hours');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'order_cancelled'
            AND ref = (SELECT max(id)::text FROM public.order_status WHERE id_business = 901))::int, 0,
  'N30 a step synced 2 hours late tells nobody');
-- 0335: on a shop PC whose clock is 90 minutes behind (apply_sync_batch sets the difference for its batch), a step made just
-- now carries a time 90 minutes old; it is not late, so the customer is told. Before, no "ready" ever reached them
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000003', 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'N30 setup: a third order');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.approve_online_order_cloud(''' ||
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND status = 'pending' LIMIT 1) || ''')', 'N30 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS trk3 \gset
SELECT is(set_config('app.sync_clock_skew', '5400', true), '5400', 'N30 setup: a batch from a PC 90 minutes behind');
INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason, created_at)
  VALUES (901, :trk3, 'cancelled', 'synced at once from a slow PC', now() - interval '90 minutes');
SELECT is(set_config('app.sync_clock_skew', '', true), '', 'N30 setup: the batch ends');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'order_cancelled'
            AND ref = (SELECT max(id)::text FROM public.order_status WHERE id_business = 901))::int, 1,
  'N30 a step from a PC 90 minutes behind, synced at once, tells the customer');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('eeeeeeee-0000-4000-8000-000000000004', 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'N30 setup: a fourth order');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.approve_online_order_cloud(''' ||
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) AND status = 'pending' LIMIT 1) || ''')', 'N30 setup: approved');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS trk4 \gset
INSERT INTO public.order_status (id_business, id_customer_order_tracking, status, cancel_reason, created_at)
  VALUES (901, :trk4, 'cancelled', 'the same time, from a right clock', now() - interval '90 minutes');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'order_cancelled'
            AND ref = (SELECT max(id)::text FROM public.order_status WHERE id_business = 901))::int, 0,
  'N30 the same time from a right clock is late: nobody');
-- the push triggers never skip during a sync push (no app.sync_push condition): a hybrid kitchen's "Done" still tells the customer
SELECT ok(pg_get_triggerdef(t.oid) NOT LIKE '%sync_push%', 'N30 ' || t.tgname || ' runs for sync pushes too')
  FROM pg_trigger t WHERE t.tgname IN ('trg_order_status_push', 'trg_debt_confirmation_push_ask', 'trg_debt_confirmation_push_denied', 'trg_reservation_order_pending_push');
SELECT ok(prosrc LIKE '%interval ''30 minutes''%', 'N30 fn_order_status_push skips a step synced more than 30 minutes late')
  FROM pg_proc WHERE proname = 'fn_order_status_push';

-- a debt: the question to the customer; a denial to the owner and those who handle debts (the waiter takes payments)
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c1'))) ->> 'id') AS bc1 \gset
-- since 0235 a debt on an app customer needs their confirmed request first (63_debt_requests); the question this file
-- tests comes from a debt made before 0235, or pushed by a shop PC still on an older version, so it is written that way
ALTER TABLE public.reservation_transaction DISABLE TRIGGER trg_reservation_transaction_debt_join;
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
  id_business_customer, id_staff) VALUES (901, 5000, 5000, 1, 'debt', 1500, 1500, :bc1, 5003);
ALTER TABLE public.reservation_transaction ENABLE TRIGGER trg_reservation_transaction_debt_join;
SELECT (SELECT id FROM public.debt_confirmation WHERE id_business = 901 AND id_customer = atk.c(1)) AS q1 \gset
SELECT is((SELECT id_customer FROM public.push_outbox WHERE id_business = 901 AND event = 'debt_question' AND ref = :'q1'), atk.c(1), 'N30 c1 is asked');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'N30 setup: c1 denies it');
SELECT atk.val((SELECT c FROM sender), 'SELECT public.push_batch(10)') AS batch3 \gset
SELECT is((SELECT string_agg(d ->> 'endpoint', ',' ORDER BY d ->> 'endpoint') FROM jsonb_array_elements(:'batch3'::jsonb) r, jsonb_array_elements(r -> 'devices') d
            WHERE r ->> 'event' = 'debt_denied' AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/all,https://fcm.googleapis.com/fcm/send/owner,https://fcm.googleapis.com/fcm/send/waiter', 'N30 denied: the owner and those who handle debts');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, false)', :q1), 'N30 setup: the same answer again');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'debt_denied')::int, 1, 'N30 a denial tells them once');

-- the owner's reminders before the paid time ends: once each. Test-only time travel, as in 23_subscription.sql: the
-- business's paid months move so they end in p_left (the receipts are append-only, so their guard is lifted for it)
CREATE FUNCTION pg_temp.ends_in(p_b bigint, p_left interval) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_shift interval;
BEGIN
  SELECT max(expire_at) - (now() + p_left) INTO v_shift FROM public.business_subscription WHERE id_business = p_b AND reversed_at IS NULL;
  ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business_subscription SET starts_at = starts_at - v_shift, expire_at = expire_at - v_shift WHERE id_business = p_b;
  ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business SET subscribed_until = (SELECT max(expire_at) FROM public.business_subscription WHERE id_business = p_b AND reversed_at IS NULL)
   WHERE id = p_b;
END $$;
SELECT pg_temp.ends_in(901, interval '6 days 20 hours');
SELECT is(public.fn_queue_paid_time_reminders() >= 1, true, 'N30 "7 days left" is queued');
SELECT is(public.fn_queue_paid_time_reminders(), 0, 'N30 the next hourly run queues it again: no');
SELECT atk.val((SELECT c FROM sender), 'SELECT public.push_batch(10)') AS batch4 \gset
SELECT is((SELECT string_agg(d ->> 'endpoint', ',') FROM jsonb_array_elements(:'batch4'::jsonb) r, jsonb_array_elements(r -> 'devices') d
            WHERE r ->> 'event' = 'paid_time_ends' AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/owner', 'N30 the reminder goes to the owner only');
SELECT is((SELECT (r -> 'data' ->> 'days')::int FROM jsonb_array_elements(:'batch4'::jsonb) r WHERE r ->> 'event' = 'paid_time_ends' AND (r ->> 'id_business')::bigint = 901),
  7, 'N30 with the days left');
SELECT pg_temp.ends_in(901, interval '20 days');
SELECT public.fn_queue_paid_time_reminders();
SELECT is((SELECT count(*) FROM public.push_outbox WHERE id_business = 901 AND event = 'paid_time_ends'
            AND ref LIKE to_char((now() + interval '20 days') AT TIME ZONE 'UTC', 'YYYY-MM-DD') || '/%')::int, 0, 'N30 a paid time ending in 20 days queues nothing');

-- 0402: a device the push service answers "try later" for. The denial above went to the owner, 'all' and the waiter: the
-- owner's device took it, the waiter's is gone, and the push service was busy for 'all'. Before, push_done marked the whole
-- row sent and 'all' never got it. Example: "Your order is ready" reaches Sara's tablet at home and never her phone.
SELECT (SELECT id FROM public.push_outbox WHERE id_business = 901 AND event = 'debt_denied') AS nd \gset
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(901, %s, ARRAY['https://fcm.googleapis.com/fcm/send/owner', 'https://fcm.googleapis.com/fcm/send/waiter'],
  ARRAY['https://fcm.googleapis.com/fcm/send/waiter']))$$, :nd)), 'true'::jsonb, 'N30 later: the devices that need no second try are noted');
SELECT is((SELECT sent_at FROM public.push_outbox WHERE id_business = 901 AND id = :nd), NULL, 'N30 later: the row is not marked sent');
SELECT is((SELECT count(*) FROM public.staff_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/waiter')::int, 0, 'N30 later: the gone device is forgotten');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) r WHERE (r ->> 'id')::bigint = :nd AND (r ->> 'id_business')::bigint = 901)::int,
  0, 'N30 later: not taken again at once');
-- test-only time travel: 3 minutes later (a claim is taken over after 2)
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nd;
SELECT is((SELECT string_agg(d ->> 'endpoint', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) r, jsonb_array_elements(r -> 'devices') d
            WHERE (r ->> 'id')::bigint = :nd AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/all', 'N30 later: 2 minutes on, only the device that still waits');
-- reported again (the sender's reply was lost), with the one that took it now: each address is noted once
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(901, %s, ARRAY['https://fcm.googleapis.com/fcm/send/owner', 'https://fcm.googleapis.com/fcm/send/all',
  'https://fcm.googleapis.com/fcm/send/all'], NULL))$$, :nd)), 'true'::jsonb, 'N30 later: noted a second time');
SELECT is((SELECT sent_to FROM public.push_outbox WHERE id_business = 901 AND id = :nd),
  ARRAY['https://fcm.googleapis.com/fcm/send/all', 'https://fcm.googleapis.com/fcm/send/owner', 'https://fcm.googleapis.com/fcm/send/waiter'], 'N30 later: each address once');
-- another business's row of the same id, a row that is not there: nothing noted
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(902, %s, ARRAY['x'], NULL))$$, :nd)), 'false'::jsonb, 'N30 later: another business''s number notes nothing');
SELECT is(atk.val((SELECT c FROM sender), $$SELECT to_jsonb(public.push_later(901, 999999, ARRAY['x'], NULL))$$), 'false'::jsonb, 'N30 later: a row that is not there notes nothing');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE 'x' = ANY (sent_to))::int, 0, 'N30 (nothing saved)');
-- every device has it now: the next try finds none and the sender marks it sent; after that nothing is noted any more
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nd;
SELECT is((SELECT r -> 'devices' FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) r WHERE (r ->> 'id')::bigint = :nd AND (r ->> 'id_business')::bigint = 901),
  '[]'::jsonb, 'N30 later: nobody left to send to');
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_done(901, %s, NULL))$$, :nd)), 'true'::jsonb, 'N30 later: then marked sent');
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(901, %s, ARRAY['late'], NULL))$$, :nd)), 'false'::jsonb, 'N30 later: a sent row is not noted');
SELECT is((SELECT count(*) FROM public.push_outbox WHERE 'late' = ANY (sent_to))::int, 0, 'N30 (nothing saved)');
-- a customer's two devices: the phone took it, the tablet must be tried later
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.save_push_subscription('https://fcm.googleapis.com/fcm/send/c5-tablet', 'key', 'secret', 'ar', 'customer')$$, 'N30 setup: c5''s tablet turns push on');
SELECT (SELECT id FROM public.push_outbox WHERE id_business = 901 AND audience = 'customer' AND id_customer = atk.c(5) AND sent_at IS NULL AND claimed_at IS NOT NULL ORDER BY id LIMIT 1) AS nc \gset
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(901, %s, ARRAY['https://fcm.googleapis.com/fcm/send/c5'], NULL))$$, :nc)), 'true'::jsonb, 'N30 later: c5''s phone has it');
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nc;
SELECT is((SELECT string_agg(d ->> 'endpoint', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) r, jsonb_array_elements(r -> 'devices') d
            WHERE (r ->> 'id')::bigint = :nc AND (r ->> 'id_business')::bigint = 901), 'https://fcm.googleapis.com/fcm/send/c5-tablet', 'N30 later: only c5''s tablet is sent again');
SELECT is(atk.run((SELECT c FROM sender), q), 'INVALID_VALUE', 'N30 refused: ' || q) FROM unnest(ARRAY[
  $$SELECT public.push_later(NULL, 1, ARRAY['x'], NULL)$$, $$SELECT public.push_later(901, NULL, ARRAY['x'], NULL)$$,
  $$SELECT public.push_later(901, 1, NULL, NULL)$$, $$SELECT public.push_later(901, 1, ARRAY[]::text[], NULL)$$,
  $$SELECT public.push_later(901, 1, ARRAY['x', NULL], NULL)$$,
  $$SELECT public.push_later(901, 1, ARRAY['x'], (SELECT array_agg('x' || g) FROM generate_series(1, 501) g))$$]) q;
-- N31 (0403): no limit on the devices that have it; a row can go to more than 500 (every staff member's of a large business).
-- Fails on 0402: 501 was INVALID_VALUE, nothing was noted, and all of them got the notification again every 2 minutes
SELECT is(atk.val((SELECT c FROM sender), format($$SELECT to_jsonb(public.push_later(901, %s,
  (SELECT array_agg('https://fcm.googleapis.com/fcm/send/many-' || g) FROM generate_series(1, 1200) g), NULL))$$, :nc)), 'true'::jsonb, 'N31 1200 devices noted on one row');
SELECT is((SELECT cardinality(sent_to) FROM public.push_outbox WHERE id_business = 901 AND id = :nc), 1201, 'N31 all of them are on the row');
-- N32 (0403): a notification never tried is taken before one waiting for another try. Fails on 0402: oldest first, so the
-- waiting row went ahead of every new notification, every 2 minutes for a day
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nc;
INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'paid_time_ends', 'atk/7', 'owner');
-- taken together, the sender is handed them in that order too (it works its batch one row after another)
SELECT is((SELECT string_agg(r ->> 'event', ',' ORDER BY n) FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) WITH ORDINALITY x(r, n)
            WHERE (r ->> 'id_business')::bigint = 901 AND (r ->> 'event' = 'paid_time_ends' OR (r ->> 'id')::bigint = :nc)),
  'paid_time_ends,' || (SELECT event FROM public.push_outbox WHERE id_business = 901 AND id = :nc), 'N32 one batch: the new notification before the one tried before');
-- and when the batch holds one row only, the new one is the one taken
UPDATE public.push_outbox SET claimed_at = NULL WHERE id_business = 901 AND ref = 'atk/7';
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nc;
SELECT is((SELECT string_agg(r ->> 'event', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(1)')) r), 'paid_time_ends', 'N32 a batch of one: the new notification');
SELECT is((SELECT string_agg(r ->> 'id', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(1)')) r), :'nc', 'N32 then the one tried before');

-- N33 (0404): each notification says whether it was taken before, so the sender sends it once more only to a device that gave
-- no answer. Fails on 0403: nothing said it, and that device got it every 2 minutes for a day
UPDATE public.push_outbox SET claimed_at = NULL WHERE id_business = 901 AND ref = 'atk/7';
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nc;
SELECT is((SELECT jsonb_object_agg(CASE WHEN (r ->> 'id')::bigint = :nc THEN 'tried' ELSE 'new' END, r -> 'again')
             FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(100)')) r
            WHERE (r ->> 'id_business')::bigint = 901 AND ((r ->> 'id')::bigint = :nc OR r ->> 'event' = 'paid_time_ends')),
  '{"new": false, "tried": true}'::jsonb, 'N33 a new notification is not again, one taken before is');

-- N34 (0413): push_batch materializes its LIMIT selection before updating push_outbox.claimed_at, so a Nested Loop plan
-- never re-runs LIMIT p_limit for additional rows and never claims more than p_limit notifications at once.
UPDATE public.push_outbox SET claimed_at = NULL WHERE id_business = 901 AND ref = 'atk/7';
UPDATE public.push_outbox SET claimed_at = now() - interval '3 minutes' WHERE id_business = 901 AND id = :nc;
SET LOCAL enable_hashjoin = off;
SET LOCAL enable_mergejoin = off;
SET LOCAL enable_material = off;
SELECT is((SELECT string_agg(r ->> 'event', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(1)')) r), 'paid_time_ends', 'N34 nested-loop plan: push_batch(1) claims only 1 row');
SELECT is((SELECT string_agg(r ->> 'id', ',') FROM jsonb_array_elements(atk.val((SELECT c FROM sender), 'SELECT public.push_batch(1)')) r), :'nc', 'N34 nested-loop plan: second push_batch(1) claims the waiting row');
SET LOCAL enable_hashjoin = DEFAULT;
SET LOCAL enable_mergejoin = DEFAULT;
SET LOCAL enable_material = DEFAULT;
SELECT ok(prosrc LIKE '%AS MATERIALIZED%', 'N34 push_batch materializes its LIMIT selection before updating')
  FROM pg_proc WHERE proname = 'push_batch';

-- the table holds its rules itself (DATABASE IS THE GATE)
SELECT is(atk.run((SELECT c FROM sender), q), c, 'N30 the table refuses: ' || q) FROM (VALUES
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'party', 'x', 'staff')$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'online_order', 'x', 'everyone')$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'online_order', 'x', 'customer')$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience, id_customer) VALUES (901, 'online_order', 'x', 'staff', gen_random_uuid())$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (901, 'online_order', '', 'staff')$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience, sent_at) VALUES (901, 'online_order', 'y', 'staff', now())$$, '23514'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience) VALUES (999999, 'online_order', 'x', 'staff')$$, '23503'),
  ($$INSERT INTO public.push_outbox (id_business, event, ref, audience, sent_to) VALUES (901, 'online_order', 'z', 'staff', ARRAY['x', NULL])$$, '23514')) v(q, c);

-- without pg_net or the Vault's two secrets (this test database), waking the sender does nothing and fails nothing
SELECT lives_ok('CALL public.wake_push_sender()', 'N30 waking the sender without its setup changes nothing');

SELECT * FROM finish();
ROLLBACK;

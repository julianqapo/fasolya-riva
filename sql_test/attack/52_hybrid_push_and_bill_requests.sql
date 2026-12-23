-- sql_test/attack/52_hybrid_push_and_bill_requests.sql — what a hybrid shop's tablets get through their shop PC (0184):
-- push sign-up passed on for the staff member the PC checked (save_push_subscription_server, remove_push_subscription_server),
-- and a customer's "Ask for the bill" kept on their seat for the shop PC to take (list_bill_requests,
-- mark_bill_requests_sent). Only the business's active PC, only its own business, only real staff and real asks; the
-- seat's two times hold their own rule (DATABASE IS THE GATE).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync \gset

-- ---------------------------------------------------------------- push, passed on by the shop PC
-- P01 a cloud business's tablets use their own cloud login
SELECT atk.refused(:'pc', $$SELECT public.save_push_subscription_server(5001, 'https://fcm.googleapis.com/fcm/send/h1', 'k', 'a', 'en')$$, 'SYNC_NOT_HYBRID',
  'P01 not for a business that works on the cloud');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as Q01 does
-- P02 the waiter the PC checked: saved for that waiter, in their language
SELECT atk.allowed(:'pc', $$SELECT public.save_push_subscription_server(5001, 'https://fcm.googleapis.com/fcm/send/h1', 'k', 'a', 'ar')$$, 'P02 the PC passes on the waiter''s sign-up');
SELECT is((SELECT id_staff::text || ':' || language FROM public.staff_push_subscription WHERE id_business = 901 AND endpoint = 'https://fcm.googleapis.com/fcm/send/h1'),
  '5001:ar', 'P02 saved for 901''s waiter, in Arabic');
-- P03 the same tablet, another staff member logs in: the device moves to them (one row)
SELECT atk.allowed(:'sync', $$SELECT public.save_push_subscription_server(5003, 'https://fcm.googleapis.com/fcm/send/h1', 'k2', 'a2', 'en')$$, 'P03 the sync login may too');
SELECT is((SELECT string_agg(id_staff::text, ',') FROM public.staff_push_subscription WHERE endpoint = 'https://fcm.googleapis.com/fcm/send/h1'), '5003', 'P03 one row, now 5003''s');
-- P04 refused: not this business's staff member, switched off, removed, incomplete or too long
SELECT atk.refused(:'pc', format('SELECT public.save_push_subscription_server(%s, %L, %L, %L, %L)', s, e, k, a, l), c, 'P04 refused: ' || d)
  FROM (VALUES (999999, 'https://fcm.googleapis.com/fcm/send/h2', 'k', 'a', 'en', 'NOT_FOUND', 'a staff member of no business here'),
               (5005, 'https://fcm.googleapis.com/fcm/send/h2', 'k', 'a', 'en', 'NOT_FOUND', 'a removed staff member'),
               (5004, 'https://fcm.googleapis.com/fcm/send/h2', 'k', 'a', 'en', 'STAFF_INACTIVE', 'a switched-off staff member'),
               (5001, '', 'k', 'a', 'en', 'INVALID_VALUE', 'no endpoint'),
               (5001, 'https://fcm.googleapis.com/fcm/send/h2', '', 'a', 'en', 'INVALID_VALUE', 'no key'),
               (5001, 'https://fcm.googleapis.com/fcm/send/h2', 'k', 'a', 'fr', 'INVALID_VALUE', 'a language the app has not'),
               (5001, 'https://fcm.googleapis.com/fcm/send/' || repeat('x', 2000), 'k', 'a', 'en', 'INVALID_VALUE', 'an endpoint too long')) v(s, e, k, a, l, c, d);
SELECT atk.refused(:'pc', $$SELECT public.save_push_subscription_server(5001, 'https://fcm.googleapis.com.evil.example/x', 'k', 'a', 'en')$$, 'PUSH_UNSUPPORTED',
  'P04 refused: an address of no push service (0394)');
SELECT atk.refused(:'pc', $$SELECT public.save_push_subscription_server(5001, 'https://fcm.googleapis.com/fcm/send/h2', 'k', 'a', NULL)$$, 'INVALID_VALUE', 'P04 refused: no language');
-- P05 nobody else passes a sign-up on: the owner, staff, a customer, anon, a PC switched off, 901's PC id under 902's name
SELECT is(atk.run(r, $$SELECT public.save_push_subscription_server(5001, 'https://fcm.googleapis.com/fcm/send/h3', 'k', 'a', 'en')$$), c, 'P05 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.owner_email(901), 'NO_PERMISSION', 'the owner''s email login'),
               (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);
SELECT is((SELECT count(*) FROM public.staff_push_subscription WHERE endpoint IN ('https://fcm.googleapis.com/fcm/send/h2', 'https://fcm.googleapis.com/fcm/send/h3')), 0::bigint,
  'P05 nothing saved by any refusal');
-- P06 off: only that staff member's own row
SELECT is(atk.val(:'pc', $$SELECT public.remove_push_subscription_server(5001, 'https://fcm.googleapis.com/fcm/send/h1')$$) ->> 'removed', 'false',
  'P06 another staff member cannot take 5003''s device off');
SELECT is(atk.val(:'pc', $$SELECT public.remove_push_subscription_server(5003, 'https://fcm.googleapis.com/fcm/send/h1')$$) ->> 'removed', 'true', 'P06 5003 turns it off');
SELECT is(atk.run(atk.staff(901, 5003), $$SELECT public.remove_push_subscription_server(5003, 'https://fcm.googleapis.com/fcm/send/h1')$$), 'NO_PERMISSION',
  'P06 a staff login never calls the PC''s function itself');

-- ---------------------------------------------------------------- "Ask for the bill" kept on the seat
-- B01 c1, seated at 901's bill 5000, asks: the PC sees it
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.ask_for_bill(901)', 'B01 c1 asks for the bill of a hybrid business');
CREATE TEMP TABLE req AS SELECT x FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_bill_requests()')) x;
SELECT is((SELECT count(*) FROM req WHERE (x ->> 'id_reservation')::bigint = 5000 AND (x ->> 'id')::bigint = atk.ctx('join_c1')::bigint), 1::bigint,
  'B01 the PC finds c1''s ask on bill 5000');
SELECT is((SELECT count(*) FROM req r JOIN public.join_table j ON j.id = (r.x ->> 'id')::bigint WHERE j.id_business <> 901), 0::bigint,
  'B01 only 901''s seats');
-- B02 the PC took it: marked, and not listed again
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_requests_sent(%L::jsonb)', (SELECT jsonb_agg(jsonb_build_object('id', (x ->> 'id')::bigint,
  'requested_at', x ->> 'requested_at')) FROM req))) ->> 'marked', (SELECT count(*)::text FROM req), 'B02 marked taken');
SELECT is(jsonb_array_length(atk.val(:'pc', 'SELECT public.list_bill_requests()')), 0, 'B02 nothing waits any more');
-- B03 c1 asks again later (the waiter brought the bill, c1 wants it again): listed again; the old time marks nothing
UPDATE public.join_table SET bill_requested_at = bill_requested_at + interval '10 minutes' WHERE id_business = 901 AND id = atk.ctx('join_c1')::bigint;
SELECT is(jsonb_array_length(atk.val(:'pc', 'SELECT public.list_bill_requests()')), 1, 'B03 a later ask waits again');
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_requests_sent(%L::jsonb)', (SELECT jsonb_agg(jsonb_build_object('id', (x ->> 'id')::bigint,
  'requested_at', x ->> 'requested_at')) FROM req))) ->> 'marked', '0', 'B03 the PC''s older time does not swallow the newer ask');
SELECT is(jsonb_array_length(atk.val(:'pc', 'SELECT public.list_bill_requests()')), 1, 'B03 ... it still waits');
-- B04 a seat left (the customer left, or the bill closed) is not listed
UPDATE public.join_table SET is_discharged = true, discharged_at = now() WHERE id_business = 901 AND id = atk.ctx('join_c1')::bigint;
SELECT is(jsonb_array_length(atk.val(:'pc', 'SELECT public.list_bill_requests()')), 0, 'B04 a seat left: nothing to take');
-- B05 nobody else reads or marks: the owner, staff, a customer, anon, a PC switched off, 901's PC id under 902's name
SELECT is(atk.run(r, q), c, 'B05 refused: ' || d || ' ' || left(q, 34))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d),
       unnest(ARRAY['SELECT public.list_bill_requests()', $$SELECT public.mark_bill_requests_sent('[]')$$]) q;
-- B06 a list that is not one is refused, and marks nothing
SELECT atk.refused(:'pc', format('SELECT public.mark_bill_requests_sent(%L::jsonb)', j), 'INVALID_VALUE', 'B06 refused: ' || d)
  FROM (VALUES ('{"id": 1}', 'not a list'), ('[{"id": "1", "requested_at": "2026-12-01T20:00:00Z"}]', 'an id that is text'),
               ('[{"id": 1}]', 'no time'), ('[{"id": 1, "requested_at": "soon"}]', 'not a time'), ('[1]', 'not an item'),
               ((SELECT jsonb_agg(jsonb_build_object('id', g, 'requested_at', '2026-12-01T20:00:00Z'))::text FROM generate_series(1, 201) g), '201 items'))
       v(j, d);
SELECT atk.refused(:'pc', 'SELECT public.mark_bill_requests_sent(NULL)', 'INVALID_VALUE', 'B06 refused: nothing');
-- B07 the seat's rule, past every function: never "taken" without an ask, or ahead of it
SELECT throws_ok($$UPDATE public.join_table SET bill_request_sent_at = bill_requested_at + interval '1 hour' WHERE id_business = 901 AND id = $$
  || atk.ctx('join_c1'), '23514', NULL, 'B07 taken ahead of the ask');
SELECT throws_ok($$UPDATE public.join_table SET bill_requested_at = NULL WHERE id_business = 901 AND id = $$ || atk.ctx('join_c1'), '23514', NULL,
  'B07 taken with no ask');
SELECT is(atk.run(atk.staff(901, 5003), $$UPDATE public.join_table SET bill_request_sent_at = now() WHERE id_business = 901$$), '42501',
  'B07 no login writes a seat');
-- B08 reads only
CREATE TEMP TABLE bfp AS SELECT atk.fp() AS v;
SELECT atk.allowed(:'pc', 'SELECT public.list_bill_requests()', 'B08 a read');
SELECT is(atk.fp(), (SELECT v FROM bfp), 'B08 nothing changed');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

SELECT * FROM finish();
ROLLBACK;

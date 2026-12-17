-- sql_test/attack/18_sync_push.sql — a hybrid business's sync push on the cloud (category Q, SYNC PUSH SESSION RULE).
-- Shows: a pushed sale is saved exactly as sent (the cloud does not add it to its totals a second time) and the SYNC
-- LOCK GUARD does not stop the push; the triggers skip only for apply_sync_batch: a login that turns the flag on
-- itself is still refused, and a forged row of another business is still refused.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- the restaurant switched to hybrid (server ...0901 is active)
SET LOCAL app.origin = '';                                          -- as on hosted Supabase

SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS drawer_before,
       (SELECT paid FROM public.reservation WHERE id_business = 901 AND id = 5000) AS paid_before \gset

-- the local PC sold and was paid 1,500 cash on bill 5000; it pushes the payment row and its own new totals
SELECT is(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload', jsonb_build_object(
      'id', 7000, 'id_business', 901, 'id_reservation', 5000, 'id_currency', 5000, 'exchange_rate', 1, 'type', 'payment',
      'payment_method', 'cash', 'is_change', false, 'amount', 1500, 'amount_in_base_currency', 1500, 'created_at', '2026-11-22T10:00:00+00:00')),
    jsonb_build_object('queue_id', 2, 'table_name', 'reservation', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(r) || jsonb_build_object('paid', r.paid + 1500, 'is_paid', r.final_total - r.paid - 1500 <= 0)
         FROM public.reservation r WHERE r.id_business = 901 AND r.id = 5000)),
    jsonb_build_object('queue_id', 3, 'table_name', 'business_summary', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(b) || jsonb_build_object('balance', b.balance + 1500)
         FROM public.business_summary b WHERE b.id_business = 901 AND b.id_currency = 5000))))::text),
  'ok', 'Q06 the active sync account pushes a payment of a hybrid business (the read-only guard does not stop it)');

SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :drawer_before + 1500::bigint,
  'Q06 the drawer is exactly what the local PC sent: +1,500 once, not twice');
SELECT is((SELECT paid FROM public.reservation WHERE id_business = 901 AND id = 5000), :paid_before + 1500::bigint,
  'Q06 the bill''s paid is exactly what the local PC sent');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id = 7000), 1::bigint,
  'Q06 the payment row is saved once');
SELECT is(current_setting('app.sync_push', true), 'off', 'Q06 the flag is off again after the push');

-- a push of a payment row alone: the cloud's own totals triggers must not run (the totals arrive as their own rows)
SELECT is(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 5, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload', jsonb_build_object(
      'id', 7001, 'id_business', 901, 'id_reservation', 5001, 'id_currency', 5000, 'exchange_rate', 1, 'type', 'payment',
      'payment_method', 'cash', 'is_change', false, 'amount', 900, 'amount_in_base_currency', 900, 'created_at', '2026-11-22T10:05:00+00:00'))))::text),
  'ok', 'Q06 a payment row pushed on its own is saved');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :drawer_before + 1500::bigint,
  'Q06 the cloud did not add the pushed 900 to the drawer itself (its triggers skipped)');

-- a login cannot use the flag: it is never fasolya_sync_apply, so every trigger still runs
SELECT set_config('app.sync_push', 'on', true);
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'HYBRID_READ_ONLY',
  'Q07 staff with app.sync_push = on are still refused by the read-only guard');
SELECT set_config('app.sync_push', 'off', true);

-- the push gate itself still refuses a row of another business
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 4, 'table_name', 'place', 'op', 'upsert', 'payload',
    jsonb_build_object('id', 5000, 'id_business', 902, 'number', 99)))::text),
  'SYNC_WRONG_BUSINESS', 'Q08 a pushed row of the clinic (902) is refused, nothing saved');

-- Q09 SYNC POSITION RULE (0070-0072): the cloud saves how far it got in the same transaction as the rows, so a restore of
-- the cloud moves it back with the data and the local server sends the lost rows again.
SELECT is((atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()')
           ->> 'last_applied_queue_id')::bigint, 5::bigint,
  'Q09 allowed: the active sync account reads the cloud''s position: queue row 5, the highest applied (the refused batch of row 4 does not count)');
SELECT is((atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()')
           ->> 'last_applied_queue_id')::bigint, 5::bigint, 'Q09 allowed: the same server''s printer login reads it too');
SELECT is((atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', 'reservation_transaction', 'op', 'upsert', 'payload',
    (SELECT to_jsonb(t) FROM public.reservation_transaction t WHERE t.id_business = 901 AND t.id = 7000))))::text)
           ->> 'last_applied_queue_id')::bigint, 5::bigint, 'Q09 a retry of an older row is skipped and never moves the position back');
-- Q10 SYNC POSITION RULE point 3 (0263): a batch the cloud saved, sent again because its reply was lost, is skipped whole.
-- Place 7100 was number 501, then renumbered 502, and a new place 7101 took 501. Fails before 0263: the re-send wrote place
-- 7100's older copy (501) again, which clashed with 7101 (place_number_key), and every retry failed with SYNC_ROW_FAILED.
SELECT jsonb_build_array(
    jsonb_build_object('queue_id', 6, 'table_name', 'place', 'op', 'upsert', 'payload',
      jsonb_build_object('id', 7100, 'id_business', 901, 'number', 501, 'status', 'available', 'is_deleted', false)),
    jsonb_build_object('queue_id', 7, 'table_name', 'place', 'op', 'upsert', 'payload',
      jsonb_build_object('id', 7100, 'id_business', 901, 'number', 502, 'status', 'available', 'is_deleted', false)),
    jsonb_build_object('queue_id', 8, 'table_name', 'place', 'op', 'upsert', 'payload',
      jsonb_build_object('id', 7101, 'id_business', 901, 'number', 501, 'status', 'available', 'is_deleted', false)))::text AS q10 \gset
SELECT is((atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', :'q10'))
           ->> 'applied')::int, 3, 'Q10 allowed: the batch is saved the first time');
SELECT is(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', :'q10'))::jsonb
           - 'dropped', '{"applied": 0, "skipped": 3, "last_applied_queue_id": 8}'::jsonb,
  'Q10 the same batch sent again is skipped whole: nothing written, no clash, the position stays at 8');
SELECT is((SELECT string_agg(id || ':' || number, ' ' ORDER BY id) FROM public.place WHERE id_business = 901 AND id IN (7100, 7101)),
  '7100:502 7101:501', 'Q10 the newer rows stay as they were');
-- a batch that starts with rows already saved and goes on with new ones saves only the new ones
SELECT is(atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)',
  jsonb_build_array(
    jsonb_build_object('queue_id', 8, 'table_name', 'place', 'op', 'upsert', 'payload',
      jsonb_build_object('id', 7101, 'id_business', 901, 'number', 501, 'status', 'available', 'is_deleted', false)),
    jsonb_build_object('queue_id', 9, 'table_name', 'place', 'op', 'upsert', 'payload',
      jsonb_build_object('id', 7101, 'id_business', 901, 'number', 503, 'status', 'available', 'is_deleted', false)))::text))::jsonb - 'dropped',
  '{"applied": 1, "skipped": 1, "last_applied_queue_id": 9}'::jsonb, 'Q10 only the row after the position is saved');
SELECT is((SELECT number FROM public.place WHERE id_business = 901 AND id = 7101), 503, 'Q10 the new row is on the cloud');
-- the skip never opens a door: a skipped row of another business still stops the whole batch
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', 'place', 'op', 'upsert', 'payload',
    jsonb_build_object('id', 7100, 'id_business', 902, 'number', 99)))::text),
  'SYNC_WRONG_BUSINESS', 'Q10 a row of the clinic (902) below the position is still refused, nothing saved');
SELECT is((SELECT last_applied_queue_id FROM public.business_sync WHERE id_business = 902), NULL::bigint,
  'Q09 another business''s position is untouched');
SELECT ok((SELECT last_synced_at > now() - interval '1 minute' FROM public.business_sync WHERE id_business = 901),
  'Q09 the cloud records when it last received the shop PC''s rows (last_synced_at, 0164: the owner''s Shop PC card)');
SELECT is((SELECT last_synced_at FROM public.business_sync WHERE id_business = 902), NULL::timestamptz, 'Q09 and only for that business');
SELECT atk.refused(atk.server(901, 'sync', 'cccccccc-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()', 'SERVER_REPLACED',
  'Q09 a server that is not the active one cannot read the position');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.get_sync_position()', 'NO_PERMISSION', 'Q09 a staff login cannot read the position');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.get_sync_position()', 'NO_PERMISSION', 'Q09 a customer cannot read the position');
SELECT is(atk.run(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'),
  'UPDATE public.business_sync SET last_applied_queue_id = 999999 WHERE id_business = 901'), '42501',
  'Q09 the sync account cannot move the position by writing business_sync directly');
-- a bad position is refused by the table itself, past every function (DATABASE IS THE GATE RULE)
SELECT throws_ok($$UPDATE public.business_sync SET last_applied_queue_id = -1 WHERE id_business = 901$$, '23514', NULL,
  'Q09 the table refuses a negative cloud position');
SELECT throws_ok($$UPDATE public.business_sync SET last_cleaned_queue_id = -1 WHERE id_business = 901$$, '23514', NULL,
  'Q09 the table refuses a negative cleaned position');
-- a restore: the cloud's position went back with its data; the server reads the lower number
UPDATE public.business_sync SET last_applied_queue_id = 2 WHERE id_business = 901;
SELECT is((atk.val(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.get_sync_position()')
           ->> 'last_applied_queue_id')::bigint, 2::bigint, 'Q09 after a restore the cloud tells the server it is back at row 2');
-- a failed batch saves no position: the whole batch rolls back together with it
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format($$SELECT public.apply_sync_batch(%L)$$,
  jsonb_build_array(jsonb_build_object('queue_id', 50, 'table_name', 'place', 'op', 'upsert', 'payload',
    jsonb_build_object('id', 5000, 'id_business', 902, 'number', 99)))::text),
  'SYNC_WRONG_BUSINESS', 'Q09 a refused batch does not move the position');
-- the shop PC then pushes its own new totals for the money rows pushed alone above (the 900 on bill 5001), after the
-- queue positions checked above and before the server changes, so the cloud's totals end as the shop PC counted them (the
-- STORED TOTALS check, run.sh)
SELECT is(atk.push_totals(901, 1000), 'ok', 'Q06 the shop PC pushes its own new totals for the rows pushed alone');
-- the freeze for hybrid and a new server start the position again: their queue numbers from 1
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 901;
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('freeze_for_hybrid')$$,
  'Q09 allowed: the cloud freezes for a switch to hybrid');
SELECT is((SELECT last_applied_queue_id FROM public.business_sync WHERE id_business = 901), NULL::bigint,
  'Q09 the freeze starts the position again (the fresh local database numbers its queue from 1)');
UPDATE public.business_sync SET last_applied_queue_id = 40 WHERE id_business = 901;
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.request_local_server(%L)', atk.secret('new')),
  'Q09 setup: a waiter asks from the new PC');
SELECT atk.allowed(atk.owner_email(901), format('SELECT public.approve_local_server(%L)', atk.pc('new')),
  'Q09 allowed: the owner pairs a new server');
SELECT is((SELECT last_applied_queue_id FROM public.business_sync WHERE id_business = 901), NULL::bigint,
  'Q09 a new server starts the position again');
SELECT is((atk.val(atk.server(901, 'sync', atk.pc('new')), 'SELECT public.get_sync_position()')
           ->> 'last_applied_queue_id')::bigint, 0::bigint, 'Q09 the new server reads 0: nothing applied yet');

-- Q11 (0328): every function that reads a table's primary key columns lists them in column order. Why: apply_sync_batch's
-- retry compared (t.id, t.id_business) with (id_business, id) whenever PostgreSQL listed them in another order, and a row sent
-- again stopped the sync as a false id collision. Fails before 0328 (apply_sync_batch's retry and delete)
SELECT is((SELECT coalesce(string_agg(DISTINCT p.proname, ', '), 'none')
             FROM pg_proc p, regexp_matches(p.prosrc, 'string_agg\(((?:[^()]|\((?:[^()]|\([^()]*\))*\))*)\)', 'g') m
            WHERE p.pronamespace = 'public'::regnamespace AND p.prosrc LIKE '%indisprimary%' AND m[1] !~* 'ORDER BY'),
  'none', 'Q11 every list of a primary key''s columns is in column order');

-- Q12 (0335): the PC's clock (sent_at) only tells the push triggers how far it is from the cloud's; a missing, broken or absurd
-- one is ignored and never stops the sync, and it lasts only for the batch
SELECT is((atk.val(atk.server(901, 'sync', atk.pc('new')), format('SELECT public.apply_sync_batch(%L)',
  jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', 'place', 'op', 'upsert', 'sent_at', 'not a time', 'payload',
    jsonb_build_object('id', 7102, 'id_business', 901, 'number', 504, 'status', 'available', 'is_deleted', false)))::text))
           ->> 'applied')::int, 1, 'Q12 a broken sent_at is ignored: the batch is saved');
SELECT is((atk.val(atk.server(901, 'sync', atk.pc('new')), format('SELECT public.apply_sync_batch(%L)',
  jsonb_build_array(jsonb_build_object('queue_id', 2, 'table_name', 'place', 'op', 'upsert', 'sent_at', '1990-01-01T00:00:00Z', 'payload',
    jsonb_build_object('id', 7103, 'id_business', 901, 'number', 505, 'status', 'available', 'is_deleted', false)))::text))
           ->> 'applied')::int, 1, 'Q12 a clock 36 years off is ignored: the batch is saved');
SELECT is((atk.val(atk.server(901, 'sync', atk.pc('new')), format('SELECT public.apply_sync_batch(%L)',
  jsonb_build_array(jsonb_build_object('queue_id', 3, 'table_name', 'place', 'op', 'upsert', 'sent_at', (now() - interval '90 minutes')::text, 'payload',
    jsonb_build_object('id', 7104, 'id_business', 901, 'number', 506, 'status', 'available', 'is_deleted', false)))::text))
           ->> 'applied')::int, 1, 'Q12 a PC 90 minutes behind: saved');
SELECT is(coalesce(current_setting('app.sync_clock_skew', true), ''), '', 'Q12 the PC''s clock counts only inside its batch');
SELECT ok(prosrc LIKE '%app.sync_clock_skew%', 'Q12 fn_order_status_push judges a synced step late on the PC''s clock')
  FROM pg_proc WHERE proname = 'fn_order_status_push';

-- Q13 (0368): a product and a menu section are saved as the shop PC sends them. Why: their CHECKs call functions the sync role
-- could not run, so every such row was refused, and product.item_left changes with every stock sale: the shop's sync stopped at
-- its first one. Fails before 0368
SELECT is((atk.val(atk.server(901, 'sync', atk.pc('new')), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 4, 'table_name', 'product', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(p) || '{"unit": "kg", "description": {"en": "cold"}}' FROM public.product p WHERE p.id_business = 901 AND p.id = 5000)),
    jsonb_build_object('queue_id', 5, 'table_name', 'menu', 'op', 'upsert', 'payload',
      (SELECT to_jsonb(m) FROM public.menu m WHERE m.id_business = 901 AND m.id = 5000)))::text))
           ->> 'applied')::int, 2, 'Q13 the shop PC''s product and menu section are saved');
SELECT is((SELECT unit || ' ' || (description ->> 'en') FROM public.product WHERE id_business = 901 AND id = 5000), 'kg cold',
  'Q13 also the unit of a product with stock and sales: the unit lock is for people, never for the sync');

-- Q14 guard: the sync role may run every function a synced table's CHECK calls, so a new CHECK cannot stop every shop's sync
SELECT is((SELECT coalesce(string_agg(DISTINCT c.relname || ': ' || p.proname, ', '), 'none')
             FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
             JOIN pg_depend d ON d.classid = 'pg_constraint'::regclass AND d.objid = k.oid AND d.refclassid = 'pg_proc'::regclass
             JOIN pg_proc p ON p.oid = d.refobjid
            WHERE k.contype = 'c' AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard')
              AND NOT has_function_privilege('fasolya_sync_apply', p.oid, 'EXECUTE')),
  'none', 'Q14 guard: the sync role may run every CHECK''s function on a synced table');

-- Q15 guard: every trigger of a synced table skips a sync push, but the ones listed with their reason. Why: 0366 made
-- trg_product_lock_fields again without that condition, so the cloud would have refused a product the shop PC had changed
SELECT is((SELECT coalesce(string_agg(t.tgname, ', ' ORDER BY t.tgname), 'none')
             FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = 'public'
            WHERE NOT t.tgisinternal AND pg_get_triggerdef(t.oid) NOT LIKE '%app.sync_push%'
              AND EXISTS (SELECT 1 FROM pg_trigger g WHERE g.tgrelid = c.oid AND g.tgname = 'trg_' || c.relname || '_mirror_guard')
              AND NOT (t.tgname = 'trg_' || c.relname || '_immutable')   -- append-only: a push never updates these rows (ON CONFLICT DO NOTHING)
              AND t.tgname <> ALL (ARRAY[
                'trg_order_status_push', 'trg_reservation_transaction_debt_confirmation',       -- the cloud itself tells or asks the customer (PUSH RULE, DEBT CONFIRMATION RULE)
                'trg_reservation_discharge_joins', 'trg_reservation_clear_bill_request'])),
  'none', 'Q15 guard: no other trigger of a synced table runs for a sync push');

SELECT * FROM finish();
ROLLBACK;

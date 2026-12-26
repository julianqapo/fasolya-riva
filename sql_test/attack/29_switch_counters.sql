-- sql_test/attack/29_switch_counters.sql — category Q13 (0142, SYNC BARRIER step 4a, GO BACK TO CLOUD): when the cloud becomes a
-- business's writer again, every id counter of a synced table is first moved past that business's highest id. On the
-- cloud each table has ONE counter shared by every business, while the local server numbered this business's rows with its
-- own counter. Before 0142 nothing moved them: the cloud's next bill could get a number the business already had (its rows
-- pushed from the shop PC), and that save failed (23505) until the shared counter passed them.
-- Riva's restaurant (901) works on its shop PC (server ...0901), then switches back; then a switch to hybrid is cancelled.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- every synced table where this business has an id the cloud's own counter has not reached ('' when none)
CREATE FUNCTION pg_temp.ahead(p_b bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE t record; v_seq text; v_max bigint; v_last bigint; v_called boolean; v_out text := '';
BEGIN
  FOR t IN SELECT c.relname FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
             AND EXISTS (SELECT 1 FROM pg_trigger tg WHERE tg.tgrelid = c.oid AND tg.tgname = 'trg_' || c.relname || '_mirror_guard')
           ORDER BY c.relname LOOP
    v_seq := pg_get_serial_sequence('public.' || quote_ident(t.relname), 'id');
    CONTINUE WHEN v_seq IS NULL;
    EXECUTE format('SELECT max(id) FROM public.%I WHERE id_business = $1', t.relname) INTO v_max USING p_b;
    EXECUTE format('SELECT last_value, is_called FROM %s', v_seq) INTO v_last, v_called;
    IF v_max > v_last OR (v_max = v_last AND NOT v_called) THEN v_out := v_out || t.relname || ' '; END IF;
  END LOOP;
  RETURN v_out;
END $f$;

-- Q13 setup: Riva works on her shop PC; it pushes a bill and its log row numbered with the ids the cloud would hand out next
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- as switch_step('freeze_for_hybrid') does
SELECT last_value + 1 AS rnext FROM public.reservation_id_seq \gset
SELECT last_value + 1 AS lnext FROM public.log_id_seq \gset
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'reservation', 'op', 'upsert', 'payload', jsonb_build_object('id', :rnext, 'id_business', 901,
      'order_type', 'takeaway', 'total', 0, 'final_total', 0, 'paid', 0, 'profit', 0, 'final_profit', 0, 'is_paid', true, 'is_discharged', false)),
    jsonb_build_object('queue_id', 2, 'table_name', 'log', 'op', 'upsert', 'payload', jsonb_build_object('id', :lnext, 'id_business', 901,
      'table_name', 'reservation', 'record_id', :rnext, 'action', 'insert', 'details', '{}'::jsonb, 'created_at', now())))::text),
  'Q13 setup: the shop PC pushes bill and log ids the cloud counter has not reached');
SELECT isnt(pg_temp.ahead(901), '', 'Q13 setup: some of Riva''s ids are ahead of the shared cloud counters');

-- Q13 the switch back to the cloud moves every counter first; the waiter's next bill saves at once
SELECT atk.allowed(atk.owner_email(901, '0', 'otp'), $$SELECT public.request_mode_switch('cloud')$$, 'Q13 setup: Riva asks to go back to the cloud');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('finish_to_cloud')$$,
  'Q13 allowed: the shop PC finishes the switch');
SELECT is(pg_temp.ahead(901), '', 'Q13 guard: no synced table holds a Riva id beyond the shared cloud counter');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$,
  'Q13 the first new bill on the cloud saves (before 0142: refused, its id was the pushed bill''s)');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.send_order(gen_random_uuid(),
    (SELECT max(id) FROM public.reservation WHERE id_business = 901 AND NOT is_discharged), '[{"id_product":5001,"quantity":1}]')$$,
  'Q13 and an order on it saves');

-- Q13 GO BACK TO CLOUD: a switch to hybrid starts, the new shop PC already pushed a bill, then the owner cancels the switch
SELECT atk.allowed(atk.owner_email(901, '0', 'otp'), $$SELECT public.set_owner_pos_login('boss', 'Pass#1234'), public.request_mode_switch('hybrid')$$,
  'Q13 setup: Riva asks for hybrid again');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('freeze_for_hybrid')$$,
  'Q13 setup: the cloud is frozen for the switch');
SELECT last_value + 1 AS rnext2 FROM public.reservation_id_seq \gset
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'reservation', 'op', 'upsert', 'payload', jsonb_build_object('id', :rnext2, 'id_business', 901,
      'order_type', 'takeaway', 'total', 0, 'final_total', 0, 'paid', 0, 'profit', 0, 'final_profit', 0, 'is_paid', true, 'is_discharged', false)))::text),
  'Q13 setup: the new shop PC already pushed a bill');
SELECT atk.allowed(atk.owner_email(901, '0', 'otp'), $$SELECT public.go_back_to_cloud()$$, 'Q13 allowed: Riva goes back to the cloud');
SELECT is(pg_temp.ahead(901), '', 'Q13 guard: after going back, no Riva id is beyond the shared cloud counter');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'Q13 the next new bill saves');

-- Q13 the counter function is internal: no login can call it
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_payments']) r
            WHERE has_function_privilege(r, 'public.fn_move_cloud_counters(bigint)', 'EXECUTE')), 0::bigint,
  'Q13 no login can move the counters itself');

-- 0411: an unused sequence (last_value = v_max, is_called = false, like a brand-new table at 1 after the shop PC synced
-- id 1) must still advance so the next cloud insert does not collide (23505). Move forward only so dev sequences never regress.
UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000901', pending_requested_by = 5001,
       pending_requested_at = now() WHERE id_business = 901;
UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
       pending_requested_at = NULL, last_applied_queue_id = NULL WHERE id_business = 901;
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT setval('public.reservation_id_seq', GREATEST(last_value + 1, 1), false) AS r_unused FROM public.reservation_id_seq \gset
SELECT atk.allowed(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.apply_sync_batch(%L)', jsonb_build_array(
    jsonb_build_object('queue_id', 1, 'table_name', 'reservation', 'op', 'upsert', 'payload', jsonb_build_object('id', :r_unused, 'id_business', 901,
      'order_type', 'takeaway', 'total', 0, 'final_total', 0, 'paid', 0, 'profit', 0, 'final_profit', 0, 'is_paid', true, 'is_discharged', false)))::text),
  'Q13 0411 setup: shop PC pushes id equal to unused sequence last_value (is_called = false)');
SELECT ok(pg_temp.ahead(901) LIKE '%reservation %', 'Q13 0411 setup: unused last_value equal to max(id) is detected as colliding');
SELECT atk.allowed(atk.owner_email(901, '0', 'otp'), $$SELECT public.request_mode_switch('cloud')$$, 'Q13 0411 setup: ask to move back');
SELECT atk.allowed(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.switch_step('finish_to_cloud')$$,
  'Q13 0411 allowed: finish_to_cloud advances unused counter');
SELECT is(pg_temp.ahead(901), '', 'Q13 0411 guard: counter moved past v_max even when v_max = last_value and is_called was false');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$,
  'Q13 0411: next cloud bill saves without 23505 duplicate key');

-- 0297: the step waits longer than deadlock_timeout for a table, so Postgres stops its cleanup (autovacuum) instead of the
-- step failing with SWITCH_BUSY (before 0297: half a second, below the 1 s deadlock_timeout). A business with no rows: no
-- counter moves. Last in the file: the wait it sets and the table locks it takes last until the ROLLBACK.
SELECT public.fn_move_cloud_counters(999999999);
SELECT cmp_ok((SELECT setting::bigint FROM pg_settings WHERE name = 'lock_timeout'), '>',
              (SELECT setting::bigint FROM pg_settings WHERE name = 'deadlock_timeout'),
  'Q13 the move waits for a table longer than deadlock_timeout, so the cleanup steps aside (before 0297: 500 ms, it gave up)');

SELECT * FROM finish();
ROLLBACK;

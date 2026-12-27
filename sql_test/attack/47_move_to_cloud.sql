-- sql_test/attack/47_move_to_cloud.sql — the cloud's side of the move back to the cloud (0171, SYNC BARRIER): the shop PC
-- learns of the owner's request from get_sync_position; the owner's card follows the move ("move": changes sent of those to
-- send, as the PC reports them) and says SWITCH_REFUSED once the PC's refusal reached the cloud's log; OUT_OF_TOUCH keeps
-- working during the move; the owner may cancel it until the cloud took over (M06, 0285). The shop PC's own steps (0172, local only) are checked here to be absent; what they do is
-- checked by sql_test/70_sync.sql, the last step on the cloud (switch_step 'finish_to_cloud') by 10_modes_and_consistency.sql and
-- 29_switch_counters.sql. M07 guards the order the shop PC repairs tables in (0325).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync \gset
CREATE FUNCTION pg_temp.card() RETURNS jsonb LANGUAGE sql AS $$ SELECT atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') $$;
-- 901 works on its shop PC (SWITCH FROM CLOUD TO HYBRID done)
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
UPDATE public.business_sync SET switch_requested_to = 'hybrid', switch_requested_at = now() - interval '1 day' WHERE id_business = 901;
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('freeze_for_hybrid')$$, 'M01 setup: frozen for the shop PC');
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('hybrid_started')$$, 'M01 setup: the shop PC took over');
UPDATE public.business_sync SET server_approved_at = now() - interval '1 day' WHERE id_business = 901;

-- M01 the PC reads the mode and the request with its position, before every batch
SELECT is(atk.val(:'sync', 'SELECT public.get_sync_position()') - 'last_applied_queue_id',
  jsonb_build_object('sync_type', 'hybrid', 'switch_requested_to', NULL, 'switch_requested_at', (SELECT switch_requested_at FROM public.business_sync WHERE id_business = 901),
    'pos_reset', NULL, 'online_payments_waiting', 0),
  'M01 hybrid, nothing asked');
UPDATE public.business_sync SET switch_requested_to = 'cloud', switch_requested_at = now() WHERE id_business = 901;   -- as request_mode_switch('cloud')
SELECT is(atk.val(:'pc', 'SELECT public.get_sync_position()') ->> 'switch_requested_to', 'cloud', 'M01 the owner asked to move back: the PC sees it');
SELECT is(atk.run(atk.owner(901), 'SELECT public.get_sync_position()'), 'NO_PERMISSION', 'M01 only the PC reads it');

-- M02 the card follows the move: nothing until the PC reports, then the changes sent of those to send
SELECT is(pg_temp.card() -> 'move', 'null'::jsonb, 'M02 not reported yet');
SELECT atk.allowed(:'sync', 'SELECT public.report_local_server(30, 80, 50)', 'M02 the PC: 30 sent of 80, 50 left');
SELECT is(pg_temp.card() -> 'move', '{"sent": 30, "to_send": 80}'::jsonb, 'M02 the card shows 30 of 80');
SELECT is(pg_temp.card() -> 'copy', 'null'::jsonb, 'M02 never shown as a copy to the shop PC');
SELECT is(pg_temp.card() ->> 'sync_problem', NULL, 'M02 no problem');
-- a report from before this request is not this move's
UPDATE public.business_sync SET copy_reported_at = now() - interval '1 hour' WHERE id_business = 901;
SELECT is(pg_temp.card() -> 'move', 'null'::jsonb, 'M02 an older report is not this move''s');

-- M03 the PC falls silent during the move: OUT_OF_TOUCH, as at any time
UPDATE public.business_sync SET unsent_reported_at = now() - interval '31 minutes', copy_reported_at = now() - interval '31 minutes',
       switch_requested_at = now() - interval '2 hours' WHERE id_business = 901;
SELECT is(pg_temp.card() ->> 'sync_problem', 'OUT_OF_TOUCH', 'M03 a silent PC during the move is seen');

-- M04 the PC refused the move (the copies differ): once its log row reaches the cloud, the card says so
SELECT atk.allowed(:'pc', format($$SELECT public.push_system_errors(%L)$$, jsonb_build_array(jsonb_build_object('id', 1, 'counter', 1,
  'table_name', NULL, 'record_id', NULL, 'id_staff', NULL, 'id_customer', NULL, 'error_source', 'sync', 'error_code', 'SYNC_CHECKSUM_MISMATCH',
  'error_message', 'refused', 'error_details', '{"tables": ["place"], "switch": true}'::jsonb, 'severity', 'critical', 'created_at', now()))), 'M04 the PC''s row arrives');
SELECT is(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M04 SWITCH_REFUSED');
-- a daily comparison's mismatch is not a refused move
UPDATE public.system_error_log SET error_details = '{"table_name": "place"}' WHERE id_business = 901 AND error_code = 'SYNC_CHECKSUM_MISMATCH';
SELECT isnt(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M04 the nightly check''s row is not a refusal');
-- the owner asks again after someone looked: an older refusal no longer counts
UPDATE public.system_error_log SET error_details = '{"tables": ["place"], "switch": true}', created_at = now() - interval '3 hours'
 WHERE id_business = 901 AND error_code = 'SYNC_CHECKSUM_MISMATCH';
SELECT isnt(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M04 a refusal before this request does not count');
SELECT is(pg_temp.card() ->> 'sync_problem', 'OUT_OF_TOUCH', 'M04 (still silent)');
-- the refusal names the request it refused (0326, 0327): its own time no longer matters. With the PC's clock 4 minutes slow it
-- is stamped before the request and still shows (before: hidden); one that names an earlier request never shows
UPDATE public.system_error_log SET error_details = jsonb_build_object('tables', '["place"]'::jsonb, 'switch', true,
         'switch_requested_at', (SELECT EXTRACT(EPOCH FROM switch_requested_at) FROM public.business_sync WHERE id_business = 901)),
       created_at = (SELECT switch_requested_at FROM public.business_sync WHERE id_business = 901) - interval '4 minutes'
 WHERE id_business = 901 AND error_code = 'SYNC_CHECKSUM_MISMATCH';
SELECT is(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M04 a refusal of this request, by a PC clock 4 minutes slow, shows');
UPDATE public.system_error_log SET error_details = jsonb_set(error_details, '{switch_requested_at}',
         to_jsonb((SELECT EXTRACT(EPOCH FROM switch_requested_at) - 3600 FROM public.business_sync WHERE id_business = 901))),
       created_at = now() + interval '1 hour'
 WHERE id_business = 901 AND error_code = 'SYNC_CHECKSUM_MISMATCH';
SELECT isnt(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M04 a refusal of an earlier request does not, even stamped by a PC clock ahead');
-- another business's refusal is not 901's
SELECT is(atk.val(atk.owner(902), 'SELECT public.get_local_server_status()') ->> 'sync_problem', NULL, 'M04 902 sees nothing of 901');

-- M06 CANCEL THE MOVE (0285): the owner takes the request back, also after a refusal; the PC sees no request, the card no move,
-- and the cloud's last step can no longer finish it. Nobody else may, and nothing of another business moves
UPDATE public.system_error_log SET created_at = now(), error_details = error_details || jsonb_build_object('switch_requested_at',
         (SELECT EXTRACT(EPOCH FROM switch_requested_at) FROM public.business_sync WHERE id_business = 901))
 WHERE id_business = 901 AND error_code = 'SYNC_CHECKSUM_MISMATCH';
SELECT is(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M06 setup: the move was refused at this request');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.cancel_move_to_cloud()', 'NO_PERMISSION', 'M06 staff with every permission cannot cancel it');
SELECT atk.refused(:'pc', 'SELECT public.cancel_move_to_cloud()', 'NO_PERMISSION', 'M06 nor the shop PC itself');
SELECT atk.refused(atk.owner(902), 'SELECT public.cancel_move_to_cloud()', 'INVALID_VALUE', 'M06 902 asked for nothing: refused');
SELECT is((SELECT switch_requested_to FROM public.business_sync WHERE id_business = 901), 'cloud', 'M06 901''s request untouched by 902');
SELECT atk.allowed(atk.owner(901), 'SELECT public.cancel_move_to_cloud()', 'M06 allowed: the owner cancels (any owner login: it switches nothing off)');
SELECT is(atk.val(:'sync', 'SELECT public.get_sync_position()') ->> 'switch_requested_to', NULL, 'M06 the PC sees no request any more');
SELECT is(pg_temp.card() ->> 'switch_requested_to', NULL, 'M06 the card: no move');
SELECT is(pg_temp.card() -> 'move', 'null'::jsonb, 'M06 no move bar');
SELECT isnt(pg_temp.card() ->> 'sync_problem', 'SWITCH_REFUSED', 'M06 the refusal goes with the request');
SELECT atk.refused(:'pc', $$SELECT public.switch_step('finish_to_cloud')$$, 'INVALID_VALUE', 'M06 the cloud''s last step can no longer finish it');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'hybrid', 'M06 the business stays on its shop PC');
SELECT atk.refused(atk.owner(901), 'SELECT public.cancel_move_to_cloud()', 'INVALID_VALUE', 'M06 cancelled twice (two tablets)');
-- a switch to the shop PC under way is not this function's (GO BACK TO CLOUD does that)
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 902;
SELECT atk.refused(atk.owner(902), 'SELECT public.cancel_move_to_cloud()', 'INVALID_VALUE', 'M06 a switch to the shop PC is not cancelled here');
SELECT is((SELECT switch_requested_to FROM public.business_sync WHERE id_business = 902), 'hybrid', 'M06 that switch untouched');
UPDATE public.business_sync SET switch_requested_to = NULL WHERE id_business = 902;
-- asked again and finished: nothing left to cancel
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_mode_switch('cloud')$$, 'M06 the owner asks again');
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('finish_to_cloud')$$, 'M06 the cloud takes over');
SELECT atk.refused(atk.owner(901), 'SELECT public.cancel_move_to_cloud()', 'INVALID_VALUE', 'M06 the move is over: nothing to cancel');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'cloud', 'M06 and the cloud stays the writer');

-- M05 the shop PC's own steps are not on the cloud: they take the business as an input (0406 kept them local only;
-- legacy compare/requeue helpers were dropped in 0441)
SELECT is(to_regprocedure(f), NULL, 'M05 not on the cloud: ' || f)
  FROM unnest(ARRAY['public.sync_barrier_lock(bigint,timestamptz)', 'public.sync_barrier_progress(bigint,boolean)',
                    'public.sync_barrier_compare(bigint,jsonb)', 'public.sync_barrier_requeue(bigint,text,boolean)',
                    'public.sync_barrier_end(bigint,boolean,text[],timestamptz)',
                    'public.next_sync_batch(bigint,integer)', 'public.check_stale_sync_queue(bigint)']) f;

-- M07 guard: no loop of foreign keys joins the synced tables (so tables can always be ordered parents-first for downloads
-- or replays). A new foreign key that closes a cycle (supplier pointing to invoice) fails here first.
SELECT is((WITH RECURSIVE synced AS (
             SELECT c.oid FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
                AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_mirror_guard')),
           edge AS (SELECT DISTINCT k.conrelid AS child, k.confrelid AS parent FROM pg_constraint k
                     WHERE k.contype = 'f' AND k.conrelid <> k.confrelid
                       AND k.conrelid IN (SELECT oid FROM synced) AND k.confrelid IN (SELECT oid FROM synced)),
           walk (start, at, path) AS (
             SELECT child, parent, ARRAY[child, parent] FROM edge
             UNION ALL
             SELECT w.start, e.parent, w.path || e.parent FROM walk w JOIN edge e ON e.child = w.at
              WHERE w.at <> w.start AND e.parent <> ALL (w.path[2:]))
          SELECT coalesce(string_agg(DISTINCT start::regclass::text, ', '), 'none') FROM walk WHERE at = start),
  'none', 'M07 no loop of foreign keys between synced tables');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/44_download.sql — the shop PC's first copy of its business (0160, LOCAL START RULE). Only the business's
-- active PC copies, only while the cloud is frozen for it (a cloud-mode business could change in the middle), only its own
-- business's rows, only the tables that sync plus Business and business_sync, and only by a table name from the list. The
-- staff's password hashes reach that PC and nobody else (PASSWORD HASH RULE: it checks logins without internet). The sync
-- worker's own functions (0161, local only) are checked here to be absent; what they do is checked by sql_test/70_sync.sql.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc, atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901') AS sync,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead') AS old_pc \gset

-- D01 a business in cloud mode is not copied: it could change during the copy
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;
SELECT atk.refused(:'pc', 'SELECT public.download_rows(NULL, 0)', 'SYNC_NOT_HYBRID', 'D01 not before the cloud is frozen');
-- the owner switches to the shop PC and the PC freezes the cloud (SWITCH FROM CLOUD TO HYBRID steps 1-2)
UPDATE public.business_sync SET switch_requested_to = 'hybrid' WHERE id_business = 901;
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('freeze_for_hybrid')$$, 'D01 setup: the cloud is frozen');

-- D02 the list: every table that syncs, Business and business_sync; never a cloud-only table
SELECT ok(atk.val(:'pc', 'SELECT public.download_rows(NULL, 0)') -> 'tables' ?& ARRAY['business', 'business_sync', 'staff', 'reservation', 'log', 'product'],
  'D02 the tables to copy');
SELECT ok(NOT (atk.val(:'pc', 'SELECT public.download_rows(NULL, 0)') -> 'tables' ?| ARRAY['customer', 'join_table', 'reservation_order_pending',
  'customer_chat', 'push_outbox', 'business_subscription', 'sync_queue', 'login_attempt']), 'D02 never a cloud-only or own-server table');
-- D02 and how many rows the copy brings (0162): every row of 901 in the listed tables but the Log, nothing of 902
SELECT is((atk.val(:'pc', 'SELECT public.download_rows(NULL, 0)') ->> 'total_rows')::bigint,
  (SELECT sum(n)::bigint FROM (SELECT t, (xpath('//n/text()', query_to_xml(format('SELECT count(*) AS n FROM public.%I WHERE %I = 901', t,
     CASE WHEN t = 'business' THEN 'id' ELSE 'id_business' END), false, false, '')))[1]::text::bigint AS n
     FROM jsonb_array_elements_text(atk.val(:'pc', 'SELECT public.download_rows(NULL, 0)') -> 'tables') t WHERE t <> 'log') c),
  'D02 total_rows: every row the copy will bring, the Log aside');
-- D03 only this business's rows, the password hashes with them (the PC checks logins itself, LOCAL LOGIN RULE)
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', $$SELECT public.download_rows('staff', 0)$$) -> 'rows') r
            WHERE (r ->> 'id_business')::bigint <> 901), 0::bigint, 'D03 no row of another business');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', $$SELECT public.download_rows('staff', 0)$$) -> 'rows') r),
  (SELECT count(*) FROM public.staff WHERE id_business = 901), 'D03 every staff row of 901');
SELECT ok(atk.val(:'pc', $$SELECT public.download_rows('staff', 0)$$) -> 'rows' -> 0 ? 'password_hash', 'D03 with the hash, for logins offline');
SELECT is(jsonb_array_length(atk.val(:'pc', $$SELECT public.download_rows('business', 0)$$) -> 'rows'), 1, 'D03 its one Business row');
SELECT is(atk.val(:'pc', $$SELECT public.download_rows('business', 0)$$) -> 'rows' -> 0 ->> 'id', '901', 'D03 and it is its own');
SELECT is(atk.val(:'pc', $$SELECT public.download_rows('staff', 1000000)$$) -> 'rows', '[]'::jsonb, 'D03 past the last page: nothing');
-- D04 both of the PC's logins may copy
SELECT atk.allowed(:'sync', $$SELECT public.download_rows('menu', 0)$$, 'D04 the sync login too');
-- D05 nobody else: a replaced PC, the owner, staff with every permission, a customer, anon; and no other business's PC
SELECT is(atk.run(:'old_pc', $$SELECT public.download_rows('staff', 0)$$), 'SERVER_REPLACED', 'D05 a replaced PC');
SELECT is(atk.run(r, $$SELECT public.download_rows('staff', 0)$$), c, 'D05 refused: ' || coalesce(r ->> 'id_staff', r ->> 'role'))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION'), (atk.staff(901, 5003), 'NO_PERMISSION'), (atk.cust(atk.c(1)), 'NO_PERMISSION'),
               (atk.anon(), '42501')) v(r, c);
SELECT is(atk.run(atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.download_rows('staff', 0)$$), 'SERVER_REPLACED',
  'D05 901''s PC id under another business''s name');
-- D06 only a table of the list, from row 0 on
SELECT is(atk.run(:'pc', format('SELECT public.download_rows(%L, 0)', t)), 'INVALID_VALUE', 'D06 refused table: ' || t)
  FROM unnest(ARRAY['customer', 'join_table', 'reservation_order_pending', 'pg_authid', 'staff; drop table x', 'login_attempt']) t;
SELECT is(atk.run(:'pc', $$SELECT public.download_rows('staff', -1)$$), 'INVALID_VALUE', 'D06 a negative offset');
SELECT is(atk.run(:'pc', $$SELECT public.download_rows('staff', NULL)$$), 'INVALID_VALUE', 'D06 no offset');
-- D07 a big business (0329): a page after the last id the PC has, the rows counted one table a call, the list alone. Before,
-- pages skipped every row before them (OFFSET) and every table was counted in one call, past the cloud's time on years of data
SELECT is(atk.val(:'pc', $$SELECT public.download_rows('staff', 0, 0)$$) -> 'rows', atk.val(:'pc', $$SELECT public.download_rows('staff', 0)$$) -> 'rows',
  'D07 from id 0: the same first page');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', format('SELECT public.download_rows(''staff'', 0, %s)',
             (SELECT min(id) FROM public.staff WHERE id_business = 901))) -> 'rows') r
            WHERE (r ->> 'id')::bigint <= (SELECT min(id) FROM public.staff WHERE id_business = 901) OR (r ->> 'id_business')::bigint <> 901), 0::bigint,
  'D07 after an id: only later rows, and only of this business');
SELECT is(jsonb_array_length(atk.val(:'pc', format('SELECT public.download_rows(''staff'', 0, %s)',
             (SELECT min(id) FROM public.staff WHERE id_business = 901))) -> 'rows'),
  (SELECT count(*)::integer - 1 FROM public.staff WHERE id_business = 901), 'D07 every later row of 901');
SELECT is(atk.val(:'pc', $$SELECT public.download_rows('staff', 0, NULL, true)$$),
  jsonb_build_object('count', (SELECT count(*) FROM public.staff WHERE id_business = 901)), 'D07 one table counted: 901''s rows only');
SELECT is(atk.val(:'pc', $$SELECT public.download_rows('business', 0, NULL, true)$$), '{"count": 1}'::jsonb, 'D07 its one Business row counted');
SELECT is(atk.val(:'pc', 'SELECT public.download_rows(NULL, 0, NULL, false)'),
  atk.val(:'pc', 'SELECT public.download_rows(NULL, 0)') - 'total_rows', 'D07 the list alone: the same tables and Log id, nothing counted');
SELECT is(atk.run(:'pc', $$SELECT public.download_rows('business_sync', 0, 0)$$), 'INVALID_VALUE', 'D07 refused: after an id on a table not keyed by it');
SELECT is(atk.run(:'pc', $$SELECT public.download_rows('staff', 0, -1)$$), 'INVALID_VALUE', 'D07 refused: a negative id');
SELECT is(atk.run(:'pc', $$SELECT public.download_rows('customer', 0, NULL, true)$$), 'INVALID_VALUE', 'D07 refused: counting a table not on the list');
SELECT is(atk.run(atk.owner(901), $$SELECT public.download_rows('staff', 0, NULL, true)$$), 'NO_PERMISSION', 'D07 refused: the owner counts nothing');
SELECT is((SELECT array_agg(DISTINCT s) FROM pg_proc p, unnest(p.proconfig) s WHERE p.oid = 'public.download_rows(text,integer,bigint,boolean)'::regprocedure
            AND s LIKE 'statement_timeout=%'), ARRAY['statement_timeout=55s'], 'D07 up to 55 seconds a call');

-- D08 the shop PC's own sync functions (0161) are not on the cloud: they take the business as an input
SELECT is(to_regprocedure(f), NULL, 'D08 not on the cloud: ' || f)
  FROM unnest(ARRAY['public.next_sync_batch(bigint,integer)', 'public.finish_sync_rows(bigint,bigint[])', 'public.fail_sync_row(bigint,bigint,text)',
                    'public.mark_server_replaced(bigint)', 'public.count_unsent_sync_rows(bigint)', 'public.check_stale_sync_queue(bigint)',
                    'public.next_system_errors(bigint,integer)', 'public.mark_system_errors_synced(bigint,bigint[])',
                    'public.carry_on_system_errors(bigint,bigint,bigint)',
                    'public.list_unsent_changes()',   -- local only; each Log row once since 0332 (70_sync.sql)
                    'public.list_product_images(bigint)', 'public.check_photo_upload(bigint)',
                    'public.mark_product_image_sent(bigint,bigint)', 'public.mark_product_image_lost(bigint,bigint)',
                    'public.apply_bill_request(bigint,bigint,timestamptz)',
                    'public.apply_online_payment(bigint,bigint,bigint,numeric,bigint,text)',
                    'public.record_online_payment_given_back(bigint,bigint,bigint,numeric,bigint,text,boolean)']) f;
-- D07 it writes nothing
SELECT atk.allowed(:'pc', $$SELECT public.download_rows('reservation', 0)$$, 'D07 a read');

-- D09 business_sync.log_download_until (0410): never negative, and no login may read or change it on the cloud
SELECT is(atk.run('{"role":"postgres"}', 'UPDATE public.business_sync SET log_download_until = -1 WHERE id_business = 901'), '23514', 'D09 negative log_download_until refused');
SELECT is(atk.run('{"role":"postgres"}', 'UPDATE public.business_sync SET log_download_until = 0 WHERE id_business = 901'), 'ok', 'D09 0 allowed');
SELECT is(atk.run('{"role":"postgres"}', 'UPDATE public.business_sync SET log_download_until = 50000 WHERE id_business = 901'), 'ok', 'D09 positive cutoff allowed');
SELECT is(atk.run('{"role":"postgres"}', 'UPDATE public.business_sync SET log_download_until = NULL WHERE id_business = 901'), 'ok', 'D09 NULL allowed');
SELECT is(atk.run(r, 'SELECT log_download_until FROM public.business_sync WHERE id_business = 901'), '42501', 'D09 unreadable by ' || d)
  FROM (VALUES (:'pc'::jsonb, 'the PC'), (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer'), (atk.anon(), 'anon')) v(r, d);
SELECT is(atk.run(r, 'UPDATE public.business_sync SET log_download_until = 0 WHERE id_business = 901'), '42501', 'D09 unwritable by ' || d)
  FROM (VALUES (:'pc'::jsonb, 'the PC'), (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer'), (atk.anon(), 'anon')) v(r, d);

SELECT * FROM finish();
ROLLBACK;

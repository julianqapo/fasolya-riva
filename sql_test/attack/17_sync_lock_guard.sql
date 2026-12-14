-- sql_test/attack/17_sync_lock_guard.sql — SYNC LOCK GUARD on the cloud (category Q).
-- Attacker: staff of a hybrid business writing through the cloud address. Expected: HYBRID_READ_ONLY, nothing saved,
-- both when app.origin is 'cloud' (local test database) and when it is empty (hosted Supabase cannot set it; 0031).
-- The matching allowed test: the same staff of a cloud-mode business can write.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

UPDATE public.business SET sync_type = 'hybrid' WHERE id = 904;   -- the hotel switched to hybrid

SET LOCAL app.origin = 'cloud';
SELECT atk.refused(atk.staff(904, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'HYBRID_READ_ONLY',
  'Q04 app.origin = cloud: a hybrid business''s cloud copy refuses a new bill');
SELECT atk.refused(atk.staff(904, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5001,"quantity":1}]'')', 'HYBRID_READ_ONLY',
  'Q04 app.origin = cloud: and a new line on an existing bill');

SET LOCAL app.origin = '';
SELECT atk.refused(atk.staff(904, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'HYBRID_READ_ONLY',
  'Q04 app.origin empty (hosted Supabase): still refused');
SELECT atk.refused(atk.owner(904), $$SELECT public.record_add_take_money(gen_random_uuid(), 1000, 5000)$$, 'HYBRID_READ_ONLY',
  'Q04 app.origin empty: the owner''s cash in is refused too');

SELECT atk.allowed(atk.staff(903, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$,
  'Q04 allowed: a cloud-mode business still writes with app.origin empty');

-- Q05 (0330, the shop PC's own database): the sync worker's look before every batch and the hourly cleanup never take the
-- business lock every order takes (only the business_sync row between them), and the look has its index. Before, after a long
-- outage every waiter's Send paused before every batch. Both exist only on the shop PC, so on the cloud build this suite runs on
-- the check finds nothing; the real check is sql_test/concurrency.sh on the local build (two sessions, the lock held)
SELECT is((SELECT coalesce(string_agg(proname, ', '), 'none') FROM pg_proc
            WHERE pronamespace = 'public'::regnamespace AND proname IN ('requeue_after_cloud_restore', 'cleanup_sync_queue')
              AND prosrc LIKE '%pg_advisory%'), 'none', 'Q05 the sync queue''s look and cleanup never take the business lock');
SELECT is(to_regprocedure('public.requeue_after_cloud_restore(bigint,bigint)') IS NULL
          OR to_regclass('public.sync_queue_completed_after_idx') IS NOT NULL, true, 'Q05 the look reads only the sent rows after the position');

SELECT * FROM finish();
ROLLBACK;

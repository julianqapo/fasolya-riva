-- sql_test/attack/27_local_server_role.sql — category Q12 (0128): the shop PC program's own role fasolya_local_server
-- can run every function it is granted, and nothing else. Before 0128 four of them ran with the caller's rights, and
-- this role writes no table itself, so each call was refused with permission denied (42501): tickets were never marked
-- printed, app orders never approved, deleted customers' details never erased, the checksum never ran.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the shop PC's own role, as the program connects to its own database (no login claims)
SELECT '{"role":"fasolya_local_server"}'::jsonb AS pc \gset

-- Can this session act as that role? On hosted Supabase the database owner may not switch to it ("permission denied to set
-- role"), so the calls below are skipped there, with the reason. Nothing is lost: on the cloud the shop PC never uses this
-- role (it is the program's role on its own database), and the guards at the end still run everywhere.
CREATE FUNCTION pg_temp.can_be_pc() RETURNS boolean LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE 'SET LOCAL ROLE fasolya_local_server';
    RESET ROLE;
    RETURN true;
  EXCEPTION WHEN insufficient_privilege THEN
    RETURN false;
  END;
END $f$;
SELECT pg_temp.can_be_pc() AS can_be_pc \gset
\if :can_be_pc

-- Q12 mark printed: a real unprinted line of business 902 is marked
SELECT atk.allowed(atk.owner(902), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')',
  (SELECT min(id) FROM public.reservation WHERE id_business = 902 AND NOT is_discharged)), 'Q12 setup: an order is sent');
SELECT array_agg(id) AS lines FROM public.reservation_order WHERE id_business = 902 AND NOT is_printed \gset
SELECT ok(cardinality(:'lines'::bigint[]) > 0, 'Q12 setup: lines wait to be marked printed');
SELECT is(atk.run(:'pc', format('SELECT public.mark_lines_printed(902, %L::bigint[])', :'lines')), 'ok', 'Q12 the shop PC marks its printed lines');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 902 AND NOT is_printed), 0::bigint, 'Q12 and they are printed');

-- Q12 the other two reach their tables (they answer with their own result or code, never permission denied)
SELECT is(atk.run(:'pc', 'SELECT public.erase_customer_delivery_data(902, gen_random_uuid())'), 'ok', 'Q12 the shop PC erases a deleted customer''s details');
SELECT is(atk.run(:'pc', $$SELECT public.approve_online_order(902, 5001, '[]', 'takeaway', NULL, NULL, NULL, NULL, NULL)$$), 'NO_PERMISSION',
  'Q12 the shop PC''s approval runs its own checks (the waiter has no online_orders permission)');

-- Q12 the nightly job runs as the database owner only, not as this role
SELECT is(atk.run(:'pc', 'CALL public.run_daily_jobs()'), '42501', 'Q12 the shop PC role cannot start the nightly job');
\else
SELECT skip('this database does not let the test switch to fasolya_local_server (hosted Supabase); the shop PC uses it only on its own database', 7);
\endif

-- Q12 guard: every function this role may call runs with its own rights, so a new one can never be refused like the four
SELECT is((SELECT coalesce(string_agg(p.oid::regprocedure::text, ', '), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('fasolya_local_server', p.oid, 'EXECUTE')
              AND NOT p.prosecdef), '', 'Q12 guard: no function granted to fasolya_local_server runs with the caller''s rights');
-- and the nightly job and its helpers are not granted to it (they run as the database owner only, 0442): checked in the
-- catalog, so also where the calls above are skipped
SELECT is(has_function_privilege('fasolya_local_server', 'public.run_daily_jobs()', 'EXECUTE'), false,
  'Q12 guard: the nightly job is not granted to fasolya_local_server');
SELECT is((SELECT count(*) FROM unnest(ARRAY['public.fn_reconcile_find(bigint,text)', 'public.fn_reconcile_fix(bigint,text,bigint)',
                             'public.make_monthly_snapshots(bigint)', 'public.cleanup_request_keys()', 'public.cleanup_login_attempts()']) f
            WHERE has_function_privilege('fasolya_local_server', f::regprocedure, 'EXECUTE')), 0::bigint,
  'Q12 guard: nightly-job helpers are not granted to fasolya_local_server (0442)');
-- and no login can call the three
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_payments']) r,
                unnest(ARRAY['public.mark_lines_printed(bigint,bigint[])', 'public.erase_customer_delivery_data(bigint,uuid)',
                             'public.approve_online_order(bigint,bigint,jsonb,public.order_type,uuid,bigint,text,text,bigint)']) f
            WHERE has_function_privilege(r, f::regprocedure, 'EXECUTE')), 0::bigint, 'Q12 no login can call the three');

SELECT * FROM finish();
ROLLBACK;

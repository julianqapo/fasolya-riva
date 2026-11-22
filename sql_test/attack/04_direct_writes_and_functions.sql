-- sql_test/attack/04_direct_writes_and_functions.sql — categories D (anonymous), E (skipping the functions),
-- P (function safety), L05 (ON DELETE rules). Generated from the catalog, so a new table or function is
-- covered without editing this file (RPC ONLY RULE, WRITE-FLOW RULE, SOFT-DELETE RULE).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- D01, P02: no function runs for PUBLIC or anon; logins only on the granted list (00_permission_matrix)
SELECT is(has_function_privilege('anon', p.oid, 'EXECUTE'), false, 'D01 anon cannot call ' || p.proname)
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace ORDER BY p.proname;
SELECT is((SELECT count(*) FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
            WHERE p.pronamespace = 'public'::regnamespace AND a.grantee = 0 AND a.privilege_type = 'EXECUTE'), 0::bigint,
  'P02 no function in public is executable by PUBLIC');

-- D02, E01: no login (anon, authenticated) may INSERT / UPDATE / DELETE / TRUNCATE any table, or use a sequence
SELECT is(has_table_privilege(r, c.oid, 'INSERT') OR has_table_privilege(r, c.oid, 'UPDATE') OR has_table_privilege(r, c.oid, 'DELETE')
       OR has_table_privilege(r, c.oid, 'TRUNCATE') OR has_table_privilege(r, c.oid, 'REFERENCES') OR has_table_privilege(r, c.oid, 'TRIGGER'),
          false, 'E01 ' || r || ' cannot write ' || c.relname)
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) r
 WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY c.relname, r;
SELECT is(has_table_privilege('anon', c.oid, 'SELECT'), false, 'D02 anon cannot read ' || c.relname)
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY c.relname;
SELECT is(has_sequence_privilege(r, c.oid, 'USAGE') OR has_sequence_privilege(r, c.oid, 'UPDATE'), false, 'E01 ' || r || ' cannot use sequence ' || c.relname)
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) r WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'S' ORDER BY c.relname, r;
-- and in practice (E02): the protected columns, written straight from a login
SELECT is(atk.run(atk.owner(901), x), '42501', 'E02 the owner writes the table directly: ' || x) FROM unnest(ARRAY[
  'UPDATE public.product_price SET price = 0 WHERE id_business = 901',
  'UPDATE public.reservation SET paid = total WHERE id_business = 901',
  'UPDATE public.reservation_order SET price_sell = 0 WHERE id_business = 901',
  'UPDATE public.product_finish SET item_left = 999 WHERE id_business = 901',
  'UPDATE public.business_summary SET balance = 10000000 WHERE id_business = 901',
  'DELETE FROM public.reservation_transaction WHERE id_business = 901',
  $$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount, amount_in_base_currency) VALUES (901, 5000, 5000, 1, 'payment', 'cash', 1, 1)$$,
  'TRUNCATE public.log']) x;

-- D03: anon sees no table through GraphQL either (it has no SELECT: D02); the schema itself
SELECT is(has_schema_privilege('anon', 'public', 'CREATE') OR has_schema_privilege('authenticated', 'public', 'CREATE'), false,
  'P03 no login can create objects in public (no look-alike tables or functions)');
SELECT is((SELECT count(*) FROM pg_namespace n WHERE n.nspname NOT LIKE 'pg\_%' AND n.nspname <> 'information_schema'
            AND (has_schema_privilege('authenticated', n.oid, 'CREATE') OR has_schema_privilege('anon', n.oid, 'CREATE'))), 0::bigint,
  'P03 no login can create objects in any schema');

-- E03: a login turns on the session flags the functions use, then acts; no rule may be skipped
SELECT is(atk.run(atk.owner(901), 'SET LOCAL session_replication_role = replica'), '42501', 'E03 a login cannot turn triggers off');
-- KNOWN BUG (REPORT.md #11): the drawer guard trusts app.reconcile, which any session can set. Not reachable
-- through the REST API (set_config is not exposed) or the local server's allow-list; reachable with a direct SQL login.
SELECT todo('app.reconcile is a plain session setting: anyone with a SQL session skips the drawer guard', 1);
SELECT atk.refused(atk.owner(901), $$SELECT set_config('app.reconcile', 'on', true), public.record_add_take_money(gen_random_uuid(), -1000000, 5000)$$,
  'INSUFFICIENT_FUNDS', 'E03 the owner sets app.reconcile = on and takes more cash than the drawer holds');

-- E04: the functions' owner may hard-delete only the tables on the SOFT-DELETE RULE's list
SELECT is(has_table_privilege('fasolya_api', c.oid, 'DELETE'),
          c.relname = ANY (ARRAY['currency', 'customer_block', 'customer_chat', 'customer_chat_message', 'customer_contact', 'customer_location',
            'customer_push_subscription', 'invoice_discount', 'menu_printer', 'product_finish', 'product_img', 'request_key',
            'reservation_discount', 'shortcut_order', 'staff_push_subscription', 'sync_queue']),
          'E04 fasolya_api DELETE on ' || c.relname || ' only if it is on the may-be-hard-deleted list')
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;
SELECT is(has_table_privilege('fasolya_api', c.oid, 'TRUNCATE'), false, 'E04 fasolya_api cannot TRUNCATE ' || c.relname)
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;

-- P01: every function in public pins its search_path to '' (no hijack through a look-alike object)
SELECT ok(EXISTS (SELECT 1 FROM unnest(COALESCE(p.proconfig, '{}')) cfg WHERE cfg IN ('search_path=""', 'search_path=')),
          'P01 ' || p.proname || ' has SET search_path = ''''')
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prolang IN (SELECT oid FROM pg_language WHERE lanname IN ('plpgsql', 'sql')) AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
 ORDER BY p.proname;

-- P04: who owns what. No function is owned by a superuser or a login role; apply_sync_batch alone is fasolya_sync_apply's
SELECT ok(pg_get_userbyid(p.proowner) = CASE WHEN p.proname = 'apply_sync_batch' THEN 'fasolya_sync_apply' ELSE 'fasolya_api' END,
          'P04 ' || p.proname || ' is owned by ' || pg_get_userbyid(p.proowner))
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e') ORDER BY p.proname;
SELECT is((SELECT rolsuper OR rolcreaterole OR rolcreatedb OR rolcanlogin FROM pg_roles WHERE rolname = r), false,
  'P04 ' || r || ' is not a superuser and cannot log in or create roles') FROM unnest(ARRAY['fasolya_api', 'fasolya_sync_apply']) r;
SELECT is((SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
            AND pg_get_userbyid(c.relowner) IN ('fasolya_api', 'fasolya_sync_apply', 'authenticated', 'anon')), 0::bigint,
  'P04 no table is owned by the function roles or a login (an owner skips RLS and has every right)');

-- every table has RLS on (no table readable without a policy)
SELECT ok(c.relrowsecurity, 'RLS is on for ' || c.relname) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;

-- L05: no foreign key deletes or empties children (CASCADE / SET NULL / SET DEFAULT), except the four sql/RULES.md names
SELECT is(array_agg(conrelid::regclass::text || ' -> ' || confrelid::regclass::text ORDER BY conrelid::regclass::text),
          ARRAY['business_summary -> currency', 'business_supplier_summary -> currency', 'business_sync -> business',
                'customer_chat_message -> customer_chat'],
          'L05 only the documented ON DELETE CASCADE keys exist')
  FROM pg_constraint WHERE contype = 'f' AND confdeltype IN ('c', 'n', 'd') AND connamespace = 'public'::regnamespace;

SELECT * FROM finish();
ROLLBACK;

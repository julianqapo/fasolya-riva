-- sql_test/attack/121_admin_shop_pcs.sql — the admin app's shop PC health table (0382). Set up by real steps: 901 is hybrid
-- with its PC, silent at first, then reporting; 903's PC is paired by its owner and runs 1.9.0; 902 has a PC waiting for its
-- owner's approval; 904 is closed. How a PC is doing is the same as the owner's own Shop PC card (fn_shop_pc_health, shared
-- with get_local_server_status). Sorted, filtered, counted and paged in the database. Only an admin reads it.
-- Categories C (who may), F (bad values), S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now())))) AS sup,
       atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc901 \gset
CREATE FUNCTION pg_temp.list(p_show text, p_search text, p_sort text, p_desc boolean, p_offset integer) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT atk.val(current_setting('atk.sup')::jsonb, format('SELECT public.admin_list_shop_pcs(%L, %L, %L, %L, %s)', p_show, p_search, p_sort, p_desc, p_offset)) $$;
SELECT set_config('atk.sup', :'sup', true);
CREATE FUNCTION pg_temp.ids(p jsonb) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(e ->> 'id', ',' ORDER BY o) FROM jsonb_array_elements(p -> 'rows') WITH ORDINALITY x(e, o) $$;
CREATE FUNCTION pg_temp.row(p_id bigint) RETURNS jsonb LANGUAGE sql AS
  $$ SELECT e FROM jsonb_array_elements(pg_temp.list('all', NULL, 'name', false, 0) -> 'rows') e WHERE (e ->> 'id')::bigint = p_id $$;

-- setup, by real steps
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- as the switch to the shop PC ends (45_shop_pc_report.sql)
SELECT atk.allowed(atk.staff(903, 5001), format('SELECT public.request_local_server(%L)', atk.secret('shop903')), 'setup: 903''s PC asks');
SELECT atk.allowed(atk.owner_email(903), format('SELECT public.approve_local_server(%L)', atk.pc('shop903')), 'setup: 903''s owner approves it');
SELECT atk.allowed(atk.server(903, 'server', atk.pc('shop903')), $$SELECT public.report_server_version('1.9.0')$$, 'setup: 903''s PC runs 1.9.0');
SELECT atk.allowed(:'pc901', $$SELECT public.report_server_version('1.10.0')$$, 'setup: 901''s PC runs 1.10.0');
SELECT atk.allowed(atk.staff(902, 5001), format('SELECT public.request_local_server(%L)', atk.secret('clinic902')), 'setup: 902''s PC asks');
SELECT atk.allowed(atk.staff(904, 5001), format('SELECT public.request_local_server(%L)', atk.secret('hotel904')), 'setup: 904''s PC asks');
UPDATE public.business SET closed_at = now() WHERE id = 904;   -- a closed business (its own steps: 41_close_business.sql)

-- S01 who is listed: a PC or a PC waiting, closed businesses left out
SELECT is(pg_temp.ids(pg_temp.list('all', 'Attack 90', 'name', false, 0)), '901,902,903', 'S01 901 and 903 with their PC, 902 waiting; not closed 904');
SELECT ok((pg_temp.row(902) ->> 'waiting_since')::timestamptz = now() AND NOT (pg_temp.row(902) ->> 'has_server')::boolean, 'S01 902 waits since now');
SELECT is(pg_temp.row(903) ->> 'server_version', '1.9.0', 'S01 903''s version');

-- S02 901 is hybrid and its PC has never reported: out of touch, exactly as its owner's card says
SELECT is(pg_temp.row(901) ->> 'sync_problem', 'OUT_OF_TOUCH', 'S02 901''s silent PC: OUT_OF_TOUCH');
SELECT is(pg_temp.row(901) ->> 'sync_problem', atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') ->> 'sync_problem', 'S02 the owner''s card says the same');
SELECT is(pg_temp.ids(pg_temp.list('problem', 'Attack 90', 'name', false, 0)), '901', 'S02 the problem filter');
SELECT is((pg_temp.list('all', NULL, 'name', false, 0) ->> 'problems')::int, (SELECT count(*) FROM jsonb_array_elements(pg_temp.list('all', NULL, 'name', false, 0) -> 'rows') e WHERE e ->> 'sync_problem' IS NOT NULL)::int,
  'S02 the problem count matches the rows');
-- S03 901's PC reports 12 changes waiting, none of which ever reached the cloud: in touch, but STUCK, as its card says
SELECT atk.allowed(:'pc901', 'SELECT public.report_local_server(NULL, NULL, 12)', 'S03 901''s PC reports');
SELECT is(pg_temp.row(901) ->> 'sync_problem', 'STUCK', 'S03 changes wait and none arrived: STUCK');
SELECT is((pg_temp.row(901) ->> 'unsent')::int, 12, 'S03 12 changes wait');
SELECT is(pg_temp.row(901) - 'id' - 'name' - 'organization_slug' - 'business_type' - 'server_version' - 'server_version_at' - 'errors_24h' - 'waiting_since' - 'has_server' - 'sync_type' - 'switch_requested_to',
  jsonb_build_object('approved_at', atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'approved_at',
    'pc_seen_at', atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'pc_seen_at',
    'unsent', 12, 'last_synced_at', atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'last_synced_at',
    'sync_problem', atk.val(atk.owner(901), 'SELECT public.get_local_server_status()') -> 'sync_problem'),
  'S03 every health field equals the owner''s card');
SELECT is(pg_temp.ids(pg_temp.list('waiting', 'Attack 90', 'name', false, 0)), '902', 'S03 the waiting filter');
SELECT atk.allowed(:'pc901', 'SELECT public.report_local_server(NULL, NULL, 0)', 'S03 every change sent');
SELECT is(pg_temp.row(901) ->> 'sync_problem', NULL, 'S03 nothing waits: no problem');
-- S04 errors in the last 24 hours, counted from the developer's log
SELECT is((pg_temp.row(e.id) ->> 'errors_24h')::int, (SELECT count(*) FROM public.system_error_log l WHERE l.id_business = e.id
           AND l.severity IN ('warning', 'critical') AND l.created_at > now() - interval '24 hours')::int, 'S04 errors of ' || e.id)
  FROM (VALUES (901), (902), (903)) e(id);
-- S05 sorts: by version by its numbers (1.9.0 before 1.10.0), none last; by changes waiting; search; paging
SELECT is(pg_temp.ids(pg_temp.list('all', 'Attack 90', 'server_version', false, 0)), '903,901,902', 'S05 1.9.0, then 1.10.0, then none');
SELECT is(pg_temp.ids(pg_temp.list('all', 'Attack 90', 'server_version', true, 0)), '901,903,902', 'S05 descending: none still last');
SELECT is(pg_temp.ids(pg_temp.list('all', 'Attack 90', 'unsent', true, 0)), '901,902,903', 'S05 by changes waiting (901 reported 0, the others none)');
SELECT is(pg_temp.ids(pg_temp.list('all', 'atk-shop', 'name', false, 0)), '903', 'S05 search by link name');
SELECT is(pg_temp.ids(pg_temp.list('all', '%', 'name', false, 0)), NULL, 'S05 % is a plain character');
SELECT is(pg_temp.ids(pg_temp.list('all', 'Attack 90', 'name', false, 2)), '903', 'S05 after the first 2');
SELECT is((pg_temp.list('all', 'Attack 90', 'name', false, 2) ->> 'total')::int, 3, 'S05 the total counts every match');

-- F01 bad values: refused
SELECT atk.refused(:'sup', format('SELECT public.admin_list_shop_pcs(%L, %L, %L, %L, %s)', sh, q, so, d, coalesce(o::text, 'NULL')), 'INVALID_VALUE', 'F01 ' || l)
  FROM (VALUES ('broken', NULL, 'name', 'false', 0, 'an unknown show'), (NULL, NULL, 'name', 'false', 0, 'no show'),
               ('all', NULL, 'cost', 'false', 0, 'an unknown sort'), ('all', NULL, 'name', NULL, 0, 'no direction'),
               ('all', repeat('x', 101), 'name', 'false', 0, 'a search too long'), ('all', NULL, 'name', 'false', -1, 'a negative offset'),
               ('all', NULL, 'name', 'false', NULL, 'no offset')) v(sh, q, so, d, o, l);
-- C01 only an admin; every business login is refused, the shop PC itself included
SELECT atk.refused(w, $$SELECT public.admin_list_shop_pcs('all', NULL, 'name', false, 0)$$, 'NO_PERMISSION',
  'C01 refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), :'pc901'::jsonb, atk.cust(atk.c(1))]) w;
SELECT ok(NOT has_function_privilege(r, 'public.fn_shop_pc_health(bigint)', 'EXECUTE'), 'C02 ' || r || ' cannot run fn_shop_pc_health')
  FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r;

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/122_admin_backups.sql — the nightly backup's report and the admin app's backup card (0383). The workflow's
-- own connection (the database owner, as these tests run) reports a copy; only an admin reads the card; no login can report.
-- Categories C (who may), F (bad values), S (state).
BEGIN;
\ir _setup.sql
SELECT FROM atk.admin_fresh();   -- the admin tables as a new database has them (_setup.sql)
SELECT * FROM no_plan();
SELECT jsonb_build_object('sub', 'aaaaaaaa-0000-4000-8000-000000000001', 'role', 'authenticated', 'email', 'support@fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'otp', 'timestamp', extract(epoch FROM now())))) AS sup \gset
SELECT atk.allowed(:'sup', 'SELECT public.admin_sign_in()', 'setup: support signs in');
CREATE FUNCTION pg_temp.card() RETURNS jsonb LANGUAGE sql AS $$ SELECT atk.val(current_setting('atk.sup')::jsonb, 'SELECT public.admin_list_backups()') $$;
SELECT set_config('atk.sup', :'sup', true);

-- S01 no copy yet (the development database keeps its real ones: put aside in this test's transaction): missing, nothing to show
DELETE FROM public.admin_backup_run;
SELECT is(pg_temp.card(), '{"rows": [], "missing": true, "latest_at": null}'::jsonb, 'S01 no copy: missing');
-- S02 the workflow reports a copy: saved once, a re-run of the step saves nothing
SELECT is(public.admin_record_backup('dev', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 5371103) ? 'already', false, 'S02 the copy is reported');
SELECT is((public.admin_record_backup('dev', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 5371103) ->> 'already')::boolean, true, 'S02 reported again: already');
SELECT is((SELECT count(*) FROM public.admin_backup_run)::int, 1, 'S02 one row');
SELECT is((pg_temp.card() ->> 'missing')::boolean, false, 'S02 a copy just now: not missing');
SELECT is(pg_temp.card() -> 'rows' -> 0 ->> 'file_name', 'fasolya-dev-2026-12-20T0459Z.dump.gpg', 'S02 the card shows it');
-- S03 the newest copy is 27 hours old: missing again; rows newest first, at most 30
UPDATE public.admin_backup_run SET finished_at = now() - interval '27 hours';
SELECT is((pg_temp.card() ->> 'missing')::boolean, true, 'S03 27 hours ago: missing');
SELECT public.admin_record_backup('dev', 'night-' || n || '.gpg', 2000) FROM generate_series(1, 31) n;
UPDATE public.admin_backup_run SET finished_at = now() - (100 - id % 100) * interval '1 minute' WHERE file_name LIKE 'night-%';
SELECT is(jsonb_array_length(pg_temp.card() -> 'rows'), 30, 'S03 the last 30');
SELECT ok((SELECT bool_and((a ->> 'finished_at')::timestamptz >= (b ->> 'finished_at')::timestamptz)
             FROM jsonb_array_elements(pg_temp.card() -> 'rows') WITH ORDINALITY x(a, i)
             JOIN jsonb_array_elements(pg_temp.card() -> 'rows') WITH ORDINALITY y(b, j) ON j = i + 1), 'S03 newest first');
SELECT is((pg_temp.card() ->> 'latest_at')::timestamptz, (SELECT max(finished_at) FROM public.admin_backup_run), 'S03 latest_at is the newest');

-- F01 bad values: refused, nothing saved
SELECT throws_ok(format('SELECT public.admin_record_backup(%L, %L, %s)', n, f, coalesce(s::text, 'NULL')), '23514', 'a folder name, a file name of 1 to 200 characters and a size over 1024 bytes', 'F01 ' || l)
  FROM (VALUES ('Prod Copy', 'a.gpg', 5000, 'a folder with capitals'), (NULL, 'a.gpg', 5000, 'no folder'), ('dev', '', 5000, 'no file'),
               ('dev', repeat('x', 201), 5000, 'a file name too long'), ('dev', E'a\nb', 5000, 'a control character'),
               ('dev', 'a.gpg', 1024, 'too small'), ('dev', 'a.gpg', NULL, 'no size')) v(n, f, s, l);
SELECT is((SELECT count(*) FROM public.admin_backup_run WHERE file_name = 'a.gpg')::int, 0, 'F01 nothing saved');

-- C01 no login may report a copy, not even an admin; only an admin reads the card
SELECT ok(NOT has_function_privilege(r, 'public.admin_record_backup(text,text,bigint)', 'EXECUTE'), 'C01 ' || r || ' cannot report a copy')
  FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r;
SELECT atk.refused(w, 'SELECT public.admin_list_backups()', 'NO_PERMISSION', 'C02 refused for ' || coalesce(w ->> 'id_staff', w ->> 'login_kind', w ->> 'email', w ->> 'role'))
  FROM unnest(ARRAY[atk.owner_email(901), atk.owner(901), atk.staff(901, 5003), atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
                    atk.cust(atk.c(1))]) w;

SELECT * FROM finish();
ROLLBACK;

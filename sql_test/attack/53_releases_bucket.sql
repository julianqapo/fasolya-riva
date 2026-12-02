-- sql_test/attack/53_releases_bucket.sql — the shop PC's updates (0188, CLAUDE.md section 2, Releases and updates): the
-- bucket 'releases' is public to read and nobody's to write but the release workflow's (the project's service key, which
-- passes storage's own checks): no storage policy names it, so no login (anon, staff, the owner, a customer, a shop PC)
-- puts, changes or removes a file there. Storage exists only on Supabase (`run.sh dev`); on the local test database every
-- test here is skipped.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.storage_val(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NULL THEN RETURN NULL; END IF;
  EXECUTE p_sql INTO v;
  RETURN v;
END $f$;
SELECT pg_catalog.to_regclass('storage.objects') IS NOT NULL AS has_storage \gset
\if :has_storage
SELECT is(pg_temp.storage_val($$SELECT public::text FROM storage.buckets WHERE id = 'releases'$$), 'true', 'U01 the releases bucket is public to read');
SELECT is(pg_temp.storage_val($$SELECT count(*)::text FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects'
                                  AND (qual LIKE '%releases%' OR with_check LIKE '%releases%')$$), '0',
  'U02 no storage policy names the bucket: no login writes it');
-- U03 every kind of login tries to put a fake release list there: refused by the table's own rights (no policy lets it)
SELECT is(atk.run(r, $$INSERT INTO storage.objects (bucket_id, name) VALUES ('releases', 'releases.json')$$) IN ('42501', 'P0001'), true,
  'U03 refused: ' || d)
  FROM (VALUES (atk.anon(), 'anon'), (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'the business''s shop PC')) v(r, d);
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'releases' AND name = 'releases.json' AND owner IS NOT NULL), 0::bigint,
  'U03 nothing saved by a login');
\else
SELECT skip('U01-U03 no storage here (not Supabase)', 4);
\endif

SELECT * FROM finish();
ROLLBACK;

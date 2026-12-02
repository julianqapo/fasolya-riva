-- sql_test/attack/20_photo_storage.sql — the photo bucket (category G, 0041, 0065, PHOTO PATH RULE). Storage exists only on
-- Supabase (run with `run.sh dev`); on the local test database every test here is skipped.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bucket(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  IF pg_catalog.to_regclass('storage.buckets') IS NULL THEN RETURN NULL; END IF;
  EXECUTE p_sql INTO v;
  RETURN v;
END $f$;
SELECT CASE WHEN pg_catalog.to_regclass('storage.buckets') IS NULL THEN skip('O01 no storage here (not Supabase)', 3) ELSE
  is(pg_temp.bucket($$SELECT public::text FROM storage.buckets WHERE id = 'products'$$), 'false', 'O01 the photo bucket is private (logins read it through the read policy)')
  || E'\n' || is(pg_temp.bucket($$SELECT file_size_limit::text FROM storage.buckets WHERE id = 'products'$$), '1048576', 'O01 a photo is 1 MB at most')
  || E'\n' || is(pg_temp.bucket($$SELECT array_to_string(allowed_mime_types, ',') FROM storage.buckets WHERE id = 'products'$$), 'image/webp',
                 'O01 only WebP images are accepted (the path the database builds ends in .webp)') END;
SELECT CASE WHEN pg_catalog.to_regclass('storage.objects') IS NULL THEN skip('O02 no storage here (not Supabase)') ELSE
  is(pg_temp.bucket($$SELECT string_agg(policyname, ', ' ORDER BY policyname) FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects'
                       AND policyname LIKE 'products%'$$),
     'products_delete_own_folder, products_read, products_read_menu, products_update_own_folder, products_write_own_folder',
     'O02 the bucket has exactly its five policies (writes only into the login''s own business folder; a visitor reads only the menu''s photos, 0190)') END;

SELECT * FROM finish();
ROLLBACK;

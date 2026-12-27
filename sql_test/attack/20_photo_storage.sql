-- sql_test/attack/20_photo_storage.sql — the photo bucket (category G, 0041, 0065, 0224, PHOTO PATH RULE). Storage exists only on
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
  is(pg_temp.bucket($$SELECT public::text FROM storage.buckets WHERE id = 'products'$$), 'true', 'O01 the photo bucket is public to read (0224: a plain address that never ends)')
  || E'\n' || is(pg_temp.bucket($$SELECT file_size_limit::text FROM storage.buckets WHERE id = 'products'$$), '1048576', 'O01 a photo is 1 MB at most')
  || E'\n' || is(pg_temp.bucket($$SELECT array_to_string(allowed_mime_types, ',') FROM storage.buckets WHERE id = 'products'$$), 'image/webp',
                 'O01 only WebP images are accepted (the path the database builds ends in .webp)') END;
SELECT CASE WHEN pg_catalog.to_regclass('storage.objects') IS NULL THEN skip('O02 no storage here (not Supabase)') ELSE
  is(pg_temp.bucket($$SELECT string_agg(policyname, ', ' ORDER BY policyname) FROM pg_policies WHERE schemaname = 'storage' AND tablename = 'objects'
                       AND policyname LIKE 'products%'$$),
     'products_delete_own_folder, products_read, products_update_own_folder, products_write_own_folder',
     'O02 the bucket has exactly its four policies (writes only into the login''s own business folder; products_read stays for signed reads, products_read_menu dropped in 0440)') END;

-- O04 public to read, never to write: every kind of login tries to put a photo where it may not (another business's folder,
-- or any folder with no login at all), and the table's own policies refuse it (0224 changed only reading)
SELECT pg_catalog.to_regclass('storage.objects') IS NOT NULL AS has_storage \gset
\if :has_storage
SELECT is(atk.run(r, pg_catalog.format($$INSERT INTO storage.objects (bucket_id, name) VALUES ('products', %L)$$, f)) IN ('42501', 'P0001'), true,
  'O04 refused: ' || d)
  FROM (VALUES (atk.anon(), '901/products/5000/990201.webp', 'a visitor, into a business''s folder'),
               (atk.cust(atk.c(1)), '901/products/5000/990202.webp', 'a customer'),
               (atk.owner(901), '902/products/5000/990203.webp', 'an owner, into another business''s folder'),
               (atk.staff(901, 5003), '902/products/5000/990204.webp', 'staff, into another business''s folder')) v(r, f, d);
SELECT is((SELECT count(*) FROM storage.objects WHERE bucket_id = 'products' AND name LIKE '90_/products/5000/9902%'), 0::bigint,
  'O04 nothing saved');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(count(*)) FROM storage.objects WHERE bucket_id <> 'products' AND bucket_id <> 'releases'$$), '0'::jsonb,
  'O05 a visitor reads nothing from any private bucket');
\else
SELECT skip('O04/O05 no storage here (not Supabase)', 6);
\endif

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/54_menu_photos.sql — category O (photo storage), 0190: a visitor who is not signed in sees the dish photos
-- a menu shows, and nothing else in the bucket. fn_menu_photo answers for every path (here, on the local test database);
-- the storage policy products_read_menu that uses it exists only on Supabase (`run.sh dev`), where the files part runs.
-- The photo rows are written straight into product_img, as 51 does: a file can only be marked uploaded once it is really in
-- storage (mark_product_image_uploaded), and the local test database has no storage.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- 901's cola (5000) and dish (5001) each have an uploaded photo; the dish also one still waiting for its file;
-- 902 (a clinic, open) has a photo of its own cola
INSERT INTO public.product_img (id, id_business, id_product, cloud_path, is_uploaded) VALUES
  (990101, 901, 5000, '901/products/5000/990101.webp', true),
  (990102, 901, 5001, '901/products/5001/990102.webp', true),
  (990103, 901, 5001, '901/products/5001/990103.webp', false),
  (990104, 902, 5000, '902/products/5000/990104.webp', true);

SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5000/990101.webp'))$$), 'true'::jsonb,
  'O03 allowed: a visitor sees the photo of a dish on an open menu');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5001/990103.webp'))$$), 'false'::jsonb,
  'O03 a photo whose file never arrived is not shown');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5001/990104.webp'))$$), 'false'::jsonb,
  'O03 a path no photo row has is not shown');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5000/990104.webp'))$$), 'false'::jsonb,
  'O03 902''s photo id under 901''s folder is not shown (path and row must be the same)');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5000/990101.webp.svg'))$$), 'false'::jsonb,
  'O03 a path that is not a photo''s shape answers false, never an error');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('../901/products/5000/990101.webp'))$$), 'false'::jsonb,
  'O03 a path with extra parts answers false');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo(NULL))$$), 'false'::jsonb, 'O03 no path answers false');

-- the dish taken off the menu (not sold now), then removed: its photo is hidden at each step
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.update_product(5001, 5000, '{"en":"Dish","ar":"-","syr":"-","ku":"-"}', 'portion', true, false, false)$$,
  'O03 setup: 901 stops selling the dish');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5001/990102.webp'))$$), 'false'::jsonb,
  'O03 the photo of a dish not sold now is not shown');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('901/products/5000/990101.webp'))$$), 'true'::jsonb,
  'O03 the cola still on the menu still is');

-- a closed place: none of its photos
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('902/products/5000/990104.webp'))$$), 'true'::jsonb, 'O03 902''s photo while it is open');
UPDATE public.business SET closed_at = now() WHERE id = 902;
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(public.fn_menu_photo('902/products/5000/990104.webp'))$$), 'false'::jsonb,
  'O03 a closed place''s photos are not shown');

-- only visitors call it: it answers only true or false, and a signed-in login reads photos through products_read
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.fn_menu_photo('901/products/5000/990101.webp')$$, '42501', 'O03 a customer login calls it');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.fn_menu_photo('901/products/5000/990101.webp')$$, '42501', 'O03 a staff login calls it');

-- O04 on Supabase: the policy lets a visitor read exactly the files fn_menu_photo allows, and write nothing
CREATE FUNCTION pg_temp.put_file(p_name text) RETURNS boolean LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NULL THEN RETURN false; END IF;
  EXECUTE 'INSERT INTO storage.objects (bucket_id, name) VALUES (''products'', $1)' USING p_name;
  RETURN true;
END $f$;
SELECT pg_temp.put_file('901/products/5000/990101.webp') AS has_storage \gset
\if :has_storage
SELECT pg_temp.put_file('901/products/5001/990102.webp');
SELECT pg_temp.put_file('901/products/5000/990199.webp');   -- a file no row points to
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(pg_catalog.array_agg(name ORDER BY name)) FROM storage.objects
            WHERE bucket_id = 'products' AND name LIKE '90_/products/%/9901%.webp'$$),
  '["901/products/5000/990101.webp"]'::jsonb,
  'O04 a visitor reads only the menu''s photo: not the dish off the menu, not the file with no row, not the closed place''s');
SELECT atk.refused(atk.anon(), $$INSERT INTO storage.objects (bucket_id, name) VALUES ('products', '901/products/5000/990198.webp')$$,
  '42501', 'O04 a visitor writes no photo');
SELECT is(atk.val(atk.anon(), $$SELECT pg_catalog.to_jsonb(count(*)) FROM storage.objects WHERE bucket_id <> 'products' AND bucket_id <> 'releases'$$),
  '0'::jsonb, 'O04 and reads nothing in the other private buckets');
\else
SELECT skip('O04 no storage here (not Supabase)', 3);
\endif

SELECT * FROM finish();
ROLLBACK;

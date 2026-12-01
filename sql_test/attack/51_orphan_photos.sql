-- sql_test/attack/51_orphan_photos.sql — photo files left in the cloud after a delete on a hybrid shop PC (0181, IMAGE SYNC
-- RULE): only the business's active shop PC lists them, only its own business's folder, only files no photo row points to
-- and older than an hour; nobody else lists any. Storage exists only on Supabase (`run.sh dev`); on the local test database
-- the files part is skipped and the refusals still run.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
-- F01 nobody but the business's active PC: the owner, staff with every permission, a customer, anon, a switched-off PC,
-- 901's PC id under 902's name
SELECT is(atk.run(r, 'SELECT public.list_orphan_product_images()'), c, 'F01 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.owner_email(901), 'NO_PERMISSION', 'the owner''s email login'),
               (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);

-- F02 on Supabase: files of 901's folder with no row, older than an hour, are listed; a file with its row, a new file and
-- another business's file are not
CREATE FUNCTION pg_temp.put_file(p_name text, p_age interval) RETURNS boolean LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_catalog.to_regclass('storage.objects') IS NULL THEN RETURN false; END IF;
  EXECUTE 'INSERT INTO storage.objects (bucket_id, name, created_at) VALUES (''products'', $1, now() - $2)' USING p_name, p_age;
  RETURN true;
END $f$;
SELECT pg_temp.put_file('901/products/5000/990001.webp', interval '2 hours') AS has_storage \gset
\if :has_storage
SELECT pg_temp.put_file('901/products/5000/990002.webp', interval '5 minutes');
SELECT pg_temp.put_file('902/products/5000/990003.webp', interval '2 hours');
INSERT INTO public.product_img (id, id_business, id_product, cloud_path, is_uploaded) VALUES (990004, 901, 5000, '901/products/5000/990004.webp', true);
SELECT pg_temp.put_file('901/products/5000/990004.webp', interval '2 hours');
CREATE TEMP TABLE orph AS SELECT atk.val(:'pc', 'SELECT public.list_orphan_product_images()') AS v;
SELECT ok((SELECT v FROM orph) ? '901/products/5000/990001.webp', 'F02 a file no row points to: listed');
SELECT ok(NOT (SELECT v FROM orph) ? '901/products/5000/990004.webp', 'F02 a file with its row: kept');
SELECT ok(NOT (SELECT v FROM orph) ? '901/products/5000/990002.webp', 'F02 a file under an hour old: kept (its delete may be on its way)');
SELECT ok(NOT (SELECT v FROM orph) ? '902/products/5000/990003.webp', 'F02 another business''s file: never listed');
\else
SELECT skip('F02 no storage here (not Supabase)', 4);
\endif
-- F03 reads only
CREATE TEMP TABLE ffp AS SELECT atk.fp() AS v;
SELECT ok(atk.run(:'pc', 'SELECT public.list_orphan_product_images()') IN ('ok', '42P01'), 'F03 a read (42P01: no storage here)');
SELECT is(atk.fp(), (SELECT v FROM ffp), 'F03 nothing changed');

SELECT * FROM finish();
ROLLBACK;

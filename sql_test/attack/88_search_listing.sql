-- sql_test/attack/88_search_listing.sql — SEARCH LISTING RULE (BUSINESS DIRECTORY RULE part 5, 0290, 0294, cloud): every open
-- business is shown unless its owner turns it off (never chosen = shown, 0294); only the owner sets it, in both modes, for
-- their own business only; a closed business never; the
-- table refuses what the function would; a visitor reads only the listed open businesses' link names (the sitemap), and
-- get_business says in_search. Categories A (another business), C (permission), D (anonymous), E (direct writes), F (bad
-- values), G (table rules), M (modes).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;
-- the slugs the sitemap gives a visitor, of the test's own businesses (others in the database may be listed too)
CREATE FUNCTION pg_temp.listed() RETURNS text LANGUAGE sql AS
  $f$ SELECT string_agg(x ->> 'slug', ',' ORDER BY x ->> 'slug') FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.list_search_listings()')) x
       WHERE x ->> 'slug' LIKE 'atk-%' $f$;

-- ---------------------------------------------------------------- S01-S02: before anyone chose (0294: shown by default)
SELECT is(pg_temp.listed(), 'atk-clinic,atk-hotel,atk-rest,atk-shop', 'S01 no owner chose: every open business is in the sitemap (fails on 0290)');
SELECT is(atk.val(atk.anon(), 'SELECT public.get_business(''atk-rest'') -> ''in_search'''), 'true'::jsonb,
  'S02 a business never chosen may be shown (fails on 0290)');
SELECT is((SELECT (x ->> 'updated_at')::timestamptz FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.list_search_listings()')) x
            WHERE x ->> 'slug' = 'atk-rest'), (SELECT created_at FROM public.business WHERE id = 901), 'S02 never chosen: its "last changed" is when it signed up');

-- ---------------------------------------------------------------- S03-S04 (C, D): who may set it
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.set_search_listing(true)', 'NO_PERMISSION', 'S03 a staff member with every permission is still not the owner');
SELECT atk.refused(atk.staff(901, 5004), 'SELECT public.set_search_listing(true)', 'STAFF_INACTIVE', 'S03 a suspended staff member');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.set_search_listing(true)', 'NO_PERMISSION', 'S03 a customer');
SELECT atk.refused(atk.anon(), 'SELECT public.set_search_listing(true)', '42501', 'S03 a visitor who is not signed in');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_search_listing(NULL)', 'INVALID_VALUE', 'S04 no choice: refused');
-- only the test's own businesses: on the development project a real test business may already show itself (run.sh dev)
SELECT is((SELECT count(*) FROM public.business_search_listing WHERE id_business IN (901, 902)), 0::bigint, 'S04 every refusal saved nothing');

-- ---------------------------------------------------------------- S05-S07: the owner turns it on and off
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_search_listing(true)', 'S05 allowed: the owner lists the business');
SELECT is((SELECT row(is_listed, id_staff)::text FROM public.business_search_listing WHERE id_business = 901),
  row(true, (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin))::text, 'S05 saved, with who set it (no Log row in hybrid)');
SELECT is(pg_temp.listed(), 'atk-clinic,atk-hotel,atk-rest,atk-shop', 'S05 the sitemap still lists it');
SELECT is(atk.val(atk.anon(), 'SELECT public.get_business(''atk-rest'') -> ''in_search'''), 'true'::jsonb, 'S05 its page may be shown');
SELECT is((SELECT (x ->> 'updated_at')::timestamptz FROM jsonb_array_elements(atk.val(atk.anon(), 'SELECT public.list_search_listings()')) x
            WHERE x ->> 'slug' = 'atk-rest'), (SELECT updated_at FROM public.business_search_listing WHERE id_business = 901), 'S05 with when it was set');
SELECT is((SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(atk.val(atk.anon(), 'SELECT public.list_search_listings() -> 0')) k),
  ARRAY['slug', 'updated_at'], 'S05 nothing else about the business');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_search_listing(true)', 'S06 a "Try again" saves the same choice again');
SELECT is((SELECT count(*) FROM public.business_search_listing WHERE id_business = 901), 1::bigint, 'S06 still one row');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_search_listing(false)', 'S07 allowed: the owner takes it out again');
SELECT is(pg_temp.listed(), 'atk-clinic,atk-hotel,atk-shop', 'S07 the sitemap no longer lists it, only it');
SELECT is(atk.val(atk.anon(), 'SELECT public.get_business(''atk-rest'') -> ''in_search'''), 'false'::jsonb, 'S07 its page is left out');

-- ---------------------------------------------------------------- S08 (A): each owner only their own business
SELECT atk.allowed(atk.owner(902), 'SELECT public.set_search_listing(false)', 'S08 allowed: another owner takes their own out');
SELECT is(pg_temp.listed(), 'atk-hotel,atk-shop', 'S08 only that business left; the first one''s choice is untouched');
SELECT atk.allowed(atk.owner(902), 'SELECT public.set_search_listing(true)', 'S08 allowed: and puts it back');

-- ---------------------------------------------------------------- S09 (M): a hybrid business sets it on the cloud too
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 904;
SET LOCAL app.origin = '';   -- as on hosted Supabase
SELECT atk.allowed(atk.owner(904), 'SELECT public.set_search_listing(false)', 'S09 allowed: a hybrid business takes itself out on the cloud');
SET LOCAL app.origin = 'cloud';
SELECT is(pg_temp.listed(), 'atk-clinic,atk-shop', 'S09 the others listed, by link name');

-- ---------------------------------------------------------------- S10: a closed business
UPDATE public.business SET closed_at = now() WHERE id = 902;
SELECT is(pg_temp.listed(), 'atk-shop', 'S10 a closed business leaves the sitemap, whatever its row says');
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT is(pg_temp.listed(), NULL, 'S10 never chosen and closed: not listed either');
SELECT is(atk.val(atk.anon(), 'SELECT public.get_business(''atk-shop'') -> ''in_search'''), 'false'::jsonb, 'S10 nor its page');
SELECT is(atk.val(atk.anon(), 'SELECT public.get_business(''atk-clinic'') -> ''in_search'''), 'false'::jsonb, 'S10 and its page is left out');
SELECT atk.refused(atk.owner(902), 'SELECT public.set_search_listing(true)', 'BUSINESS_CLOSED', 'S10 its owner can no longer change it');

-- ---------------------------------------------------------------- S11 (C): who reads the table
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT string_agg(id_business::text, '','') FROM public.business_search_listing'), '901',
  'S11 staff see only their own business''s choice');
SELECT is(atk.q(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.business_search_listing'), '0', 'S11 a customer reads no row of the table');
SELECT is(atk.run(atk.anon(), 'SELECT count(*) FROM public.business_search_listing'), '42501', 'S11 a visitor cannot read the table');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.list_search_listings()', '42501', 'S11 the sitemap list is for visitors only, not logins');

-- ---------------------------------------------------------------- S12 (E, G): direct writes and table rules
SELECT is(atk.run(atk.owner(901), x), '42501', 'S12 the owner writes the table straight: ' || x) FROM unnest(ARRAY[
  $$UPDATE public.business_search_listing SET is_listed = true WHERE id_business = 901$$,
  $$DELETE FROM public.business_search_listing WHERE id_business = 901$$,
  $$INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (903, true, 5001)$$]) x;
SELECT is(pg_temp.direct(x), c, 'S12 the table refuses: ' || x) FROM (VALUES
  ('INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (903, NULL, 5001)', '23502'),
  ('INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (903, true, 424242)', '23503'),
  ('INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (424242, true, 5001)', '23503'),
  ('INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (901, true, 5001)', '23505'),
  ('INSERT INTO public.business_search_listing (id_business, is_listed, id_staff) VALUES (903, false, (SELECT id FROM public.staff WHERE id_business = 903 LIMIT 1))', 'saved')) v(x, c);

SELECT * FROM finish();
ROLLBACK;

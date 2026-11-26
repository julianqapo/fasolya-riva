-- sql_test/attack/25_business_directory.sql — BUSINESS DIRECTORY RULE (cloud). Part 1 (0117): only the owner sets where
-- the business is, in both modes, for their own business only; every bad value is refused by the function and by the
-- table itself; the business page shows it. Categories A (another business), C (permission), E (direct writes),
-- F (bad values), G (table rules), M (modes).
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
SELECT id AS erbil FROM public.city WHERE name_en = 'Erbil' \gset
SELECT id AS duhok FROM public.city WHERE name_en = 'Duhok' \gset

-- ---------------------------------------------------------------- B01-B09: setting the location
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.19, 44.01)$$, :erbil),
  'NO_PERMISSION', 'B01 a staff member with every permission is still not the owner');
SELECT atk.refused(atk.staff(901, 5004), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.19, 44.01)$$, :erbil),
  'STAFF_INACTIVE', 'B01 a suspended staff member');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.19, 44.01)$$, :erbil),
  'NO_PERMISSION', 'B01 a customer');
SELECT atk.refused(atk.anon(), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.19, 44.01)$$, :erbil),
  '42501', 'B01 a visitor who is not signed in');

SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_business_location(%s, '  100 Street ', 'Building 4', 'next to the big mosque', 36.1911704, 44.0094300)$$, :erbil),
  'B02 allowed: the owner sets the location');
SELECT is((SELECT row(id_city, street, unit_number, directions, latitude, longitude)::text FROM public.business_location WHERE id_business = 901),
  row(:erbil::bigint, '100 Street', 'Building 4', 'next to the big mosque', 36.191170::numeric(8,6), 44.009430::numeric(9,6))::text,
  'B02 saved trimmed, the point rounded to 6 places (about 10 cm)');
SELECT is((SELECT id_staff FROM public.business_location WHERE id_business = 901), (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin),
  'B02 the row records who set it (no Log row in hybrid, so the row is the record)');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_business_location(%s, 'Zakho Road', NULL, '', NULL, NULL)$$, :duhok),
  'B03 allowed: setting it again replaces it; no map point is allowed');
SELECT is((SELECT row(id_city, street, unit_number, directions, latitude)::text FROM public.business_location WHERE id_business = 901),
  row(:duhok::bigint, 'Zakho Road', NULL::text, NULL::text, NULL::numeric)::text, 'B03 one row, replaced; an empty note is saved as empty');
SELECT is((SELECT count(*) FROM public.business_location WHERE id_business = 901), 1::bigint, 'B03 still one location for the business');

SELECT atk.refused(atk.owner(901), x, c, 'B04 refused: ' || x) FROM (VALUES
  ('SELECT public.set_business_location(424242, ''100 Street'', NULL, NULL, NULL, NULL)', 'NOT_FOUND'),
  (format('SELECT public.set_business_location(%s, ''   '', NULL, NULL, NULL, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, NULL, NULL, NULL, NULL, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, repeat(''x'', 201), NULL, NULL, NULL, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', repeat(''x'', 201), NULL, NULL, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', NULL, repeat(''x'', 501), NULL, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', NULL, NULL, 36.19, NULL)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', NULL, NULL, NULL, 44.01)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', NULL, NULL, 91, 44.01)', :erbil), 'INVALID_VALUE'),
  (format('SELECT public.set_business_location(%s, ''S'', NULL, NULL, 36.19, -181)', :erbil), 'INVALID_VALUE'),
  ('SELECT public.set_business_location(NULL, ''S'', NULL, NULL, NULL, NULL)', 'NOT_FOUND')) v(x, c);

-- B05 (A): the owner of 902 changes only 902; nothing names another business, so 901's row is untouched
SELECT atk.allowed(atk.owner(902), format($$SELECT public.set_business_location(%s, 'Clinic Street', NULL, NULL, NULL, NULL)$$, :erbil),
  'B05 allowed: another owner sets their own location');
SELECT is((SELECT street FROM public.business_location WHERE id_business = 901), 'Zakho Road', 'B05 the first business''s location is untouched');

-- B06 (M): a hybrid business sets it on the cloud too (its cloud Log is read-only, so the function writes none)
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 904;
SET LOCAL app.origin = '';   -- as on hosted Supabase
SELECT atk.allowed(atk.owner(904), format($$SELECT public.set_business_location(%s, 'Hotel Street', NULL, NULL, 36.2, 44.0)$$, :erbil),
  'B06 allowed: a hybrid business sets its location on the cloud');
SET LOCAL app.origin = 'cloud';
-- B07: a closed business cannot (CLOSED BUSINESS RULE)
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT atk.refused(atk.owner(903), format($$SELECT public.set_business_location(%s, 'Shop Street', NULL, NULL, NULL, NULL)$$, :erbil),
  'BUSINESS_CLOSED', 'B07 a closed business');

-- B08: the business page shows it, with the city and country names
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_business(''atk-rest'') -> ''location'' -> ''city'' -> ''name_en'''), '"Duhok"'::jsonb,
  'B08 the customer sees the city');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_business(''atk-rest'') -> ''location'' -> ''country'' -> ''code'''), '"IQ"'::jsonb,
  'B08 and the country');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_business(''atk-clinic'') -> ''location'' -> ''street'''), '"Clinic Street"'::jsonb,
  'B08 each business shows its own location');
UPDATE public.business SET closed_at = NULL WHERE id = 903;
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.get_business(''atk-shop'') -> ''location'''), 'null'::jsonb,
  'B08 a business with no location yet shows none');

-- B09 (C): staff read their own business's location, never another's; customers never read the table itself
SELECT is(atk.q(atk.staff(901, 5002), 'SELECT string_agg(id_business::text, '','') FROM public.business_location'), '901',
  'B09 staff see only their own business''s location');
SELECT is(atk.q(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.business_location'), '0', 'B09 a customer reads no row of the table');

-- ---------------------------------------------------------------- B10: direct writes and table rules
SELECT is(atk.run(atk.owner(901), x), '42501', 'B10 the owner writes the table straight: ' || x) FROM unnest(ARRAY[
  $$UPDATE public.business_location SET street = 'X' WHERE id_business = 901$$,
  $$DELETE FROM public.business_location WHERE id_business = 901$$,
  format($$INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (903, %s, 'X', 5001)$$, :erbil)]) x;
SELECT is(pg_temp.direct(x), c, 'B10 the table refuses: ' || x) FROM (VALUES
  ('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (903, 424242, ''X'', 5001)', '23503'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (903, %s, '' '', 5001)', :erbil), '23514'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, unit_number, id_staff) VALUES (903, %s, ''X'', '' '', 5001)', :erbil), '23514'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, latitude, id_staff) VALUES (903, %s, ''X'', 36, 5001)', :erbil), '23514'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, latitude, longitude, id_staff) VALUES (903, %s, ''X'', 36, 190, 5001)', :erbil), '23514'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (903, %s, ''X'', 424242)', :erbil), '23503'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (424242, %s, ''X'', 5001)', :erbil), '23503'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (901, %s, ''X'', 5001)', :erbil), '23505'),
  (format('INSERT INTO public.business_location (id_business, id_city, street, id_staff) VALUES (903, %s, ''Allowed'', 5001)', :erbil), 'saved')) v(x, c);

SELECT * FROM finish();
ROLLBACK;

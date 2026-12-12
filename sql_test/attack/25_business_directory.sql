-- sql_test/attack/25_business_directory.sql — BUSINESS DIRECTORY RULE (cloud). Part 1 (0117): only the owner sets where
-- the business is, in both modes, for their own business only; every bad value is refused by the function and by the
-- table itself; the business page shows it. Part 2 (0119): search by name, type, city and "near me", pinned businesses
-- first, closed ones never, pages of 30; pins are each customer's own, idempotent, deleted with the account; a visitor
-- who is not signed in may look at a business by its link, and do nothing else. Categories A (another business or
-- customer), C (permission), D (anonymous), E (direct writes), F (bad values), G (table rules), M (modes).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    -- 'saved', a guard trigger's code (ERROR LAYERS RULE), or the SQLSTATE of a CHECK / UNIQUE / FOREIGN KEY
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;
SELECT id AS erbil FROM public.city WHERE name_en = 'Erbil' \gset
SELECT id AS duhok FROM public.city WHERE name_en = 'Duhok' \gset
SELECT id AS toronto_b11 FROM public.city WHERE name_en = 'Toronto' \gset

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

-- ---------------------------------------------------------------- B11 (0120): the point is at most 50 km from the city
-- Fails on 0117-0119, where an Erbil restaurant could save a point taken in Duhok, about 120 km away.
SELECT atk.refused(atk.owner(901), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.867, 42.988)$$, :erbil),
  'LOCATION_TOO_FAR', 'B11 Erbil picked, the point taken in Duhok: refused, nothing saved');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.5, 44.0)$$, :erbil),
  'B11 allowed: a point about 34 km from Erbil''s centre (the edge of a big city)');
SELECT is(pg_temp.direct(format('UPDATE public.business_location SET id_city = %s WHERE id_business = 901', :toronto_b11)), 'LOCATION_TOO_FAR',
  'B11 the table refuses a city changed under the point, written past the function');
SELECT is(pg_temp.direct('UPDATE public.business_location SET latitude = 36.867, longitude = 42.988 WHERE id_business = 901'), 'LOCATION_TOO_FAR',
  'B11 the table refuses a point moved 120 km away, written past the function');
SELECT is(pg_temp.direct(format('UPDATE public.business_location SET id_city = %s, latitude = NULL, longitude = NULL WHERE id_business = 901', :toronto_b11)),
  'saved', 'B11 allowed: a new city with no point');

-- ---------------------------------------------------------------- D01-D15 (0119): search, pins, look before signing in
SELECT id AS toronto FROM public.city WHERE name_en = 'Toronto' \gset
UPDATE public.business SET name = v.n FROM (VALUES (901, 'Riva Grill'), (902, 'Riva Clinic'), (903, 'Corner Shop'), (904, 'Lake Hotel')) v(b, n)
 WHERE id = v.b;
UPDATE public.business SET sync_type = 'cloud' WHERE id = 904;
UPDATE public.business SET closed_at = now() WHERE id NOT BETWEEN 901 AND 904;   -- only this file's four businesses are open
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_business_location(%s, '100 Street', NULL, NULL, 36.191170, 44.009430)$$, :erbil), 'D00 setup: Riva Grill in Erbil');
SELECT atk.allowed(atk.owner(902), format($$SELECT public.set_business_location(%s, 'Clinic Street', NULL, NULL, 36.867, 42.988)$$, :duhok), 'D00 setup: Riva Clinic in Duhok');
SELECT atk.allowed(atk.owner(904), format($$SELECT public.set_business_location(%s, 'Lake Road', NULL, NULL, 43.6533, -79.3839)$$, :toronto), 'D00 setup: Lake Hotel in Toronto');
-- 903 Corner Shop has no location
CREATE FUNCTION pg_temp.names(p_claims jsonb, p_sql text) RETURNS text LANGUAGE sql AS
  $$ SELECT string_agg(r ->> 'name', ', ' ORDER BY o) FROM jsonb_array_elements(atk.val(p_claims, p_sql) -> 'results') WITH ORDINALITY x(r, o) $$;
SELECT atk.c(1) AS c1, atk.c(2) AS c2 \gset

SELECT is(pg_temp.names(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)'),
  'Corner Shop, Lake Hotel, Riva Clinic, Riva Grill', 'D01 the home list: every open business of every type, by name');
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('riva', NULL, NULL, NULL, NULL, 0)$$), 'Riva Clinic, Riva Grill',
  'D02 by part of the name, any letter case');
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('atk-sh', NULL, NULL, NULL, NULL, 0)$$), 'Corner Shop',
  'D02 by part of the link name');
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('%', NULL, NULL, NULL, NULL, 0)$$), NULL,
  'D02 a typed % is a plain character, not "everything"');
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses(NULL, 'clinic', NULL, NULL, NULL, 0)$$), 'Riva Clinic',
  'D03 by business type');
SELECT is(pg_temp.names(atk.cust(:'c1'), format('SELECT public.search_businesses(NULL, NULL, %s, NULL, NULL, 0)', :erbil)), 'Riva Grill',
  'D04 by city');
SELECT is(pg_temp.names(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, 36.19, 44.01, 0)'),
  'Riva Grill, Riva Clinic, Lake Hotel', 'D05 near me: nearest first; a business without a map point is left out');
SELECT is(atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, 36.19, 44.01, 0) -> ''results'' -> 0 -> ''distance_km'''),
  '0.1'::jsonb, 'D05 with the distance in km, rounded to 0.1');
SELECT ok((atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, 36.19, 44.01, 0) -> ''results'' -> 1 -> ''distance_km''') #>> '{}')::numeric
  BETWEEN 110 AND 130, 'D05 Duhok is about 120 km from Erbil in a straight line');
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('riva', 'restaurant', NULL, NULL, NULL, 0)$$), 'Riva Grill',
  'D05 filters combine');

-- D16 (0214): the typed text also finds a city, in any language. Fails on 0213, where "erbil" found nothing.
SELECT is(pg_temp.names(atk.cust(:'c1'), format('SELECT public.search_businesses(%L, NULL, NULL, NULL, NULL, 0)', v.typed)), v.found, 'D16 typed ' || v.typed)
  FROM (VALUES ('erbil', 'Riva Grill'), ('Duh', 'Riva Clinic'), ('toronto', 'Lake Hotel'),
    ((SELECT name_ar FROM public.city WHERE id = :erbil), 'Riva Grill'), ((SELECT name_ku FROM public.city WHERE id = :erbil), 'Riva Grill'),
    ('اربيل', 'Riva Grill')) v(typed, found);   -- the last one without the hamza of أربيل, as most people type it
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('erbil', 'clinic', NULL, NULL, NULL, 0)$$), NULL, 'D16 with a type: no clinic in Erbil');
UPDATE public.business SET name = 'مطعم الأمل' WHERE id = 901;
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('الامل', NULL, NULL, NULL, NULL, 0)$$), 'مطعم الأمل', 'D16 a name typed without its hamza is found');
UPDATE public.business SET name = 'Riva Grill' WHERE id = 901;

-- D06: pins come first, for that customer only
SELECT atk.allowed(atk.cust(:'c1'), 'SELECT public.add_favourite_business(904)', 'D06 allowed: c1 pins Lake Hotel');
SELECT atk.allowed(atk.cust(:'c1'), 'SELECT public.add_favourite_business(904)', 'D06 pinning it again (a double tap) is fine');
SELECT is((SELECT count(*) FROM public.customer_favourite_business WHERE id_customer = :'c1'), 1::bigint, 'D06 still one pin');
SELECT is(pg_temp.names(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)'),
  'Lake Hotel, Corner Shop, Riva Clinic, Riva Grill', 'D06 the pinned business comes first in the home list');
SELECT is(pg_temp.names(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, 36.19, 44.01, 0)'),
  'Lake Hotel, Riva Grill, Riva Clinic', 'D06 and first in "near me", even far away');
SELECT is(atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(''lake'', NULL, NULL, NULL, NULL, 0) -> ''results'' -> 0 -> ''is_favourite'''),
  'true'::jsonb, 'D06 marked as pinned');
SELECT is(pg_temp.names(atk.cust(:'c2'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)'),
  'Corner Shop, Lake Hotel, Riva Clinic, Riva Grill', 'D06 (A) another customer does not get c1''s pins');

-- D07: closed businesses
UPDATE public.business SET closed_at = now() WHERE id = 903;
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses('corner', NULL, NULL, NULL, NULL, 0)$$), NULL, 'D07 a closed business never appears');
SELECT atk.refused(atk.cust(:'c1'), 'SELECT public.add_favourite_business(903)', 'BUSINESS_CLOSED', 'D07 a closed business cannot be pinned');
UPDATE public.business SET closed_at = now() WHERE id = 904;
SELECT is(pg_temp.names(atk.cust(:'c1'), $$SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)$$), 'Riva Clinic, Riva Grill',
  'D07 a pinned business that closes disappears from the list');
SELECT is((SELECT count(*) FROM public.customer_favourite_business WHERE id_customer = :'c1' AND id_business = 904), 1::bigint,
  'D07 but the pin stays, so the customer can still unpin it');
SELECT atk.allowed(atk.cust(:'c1'), 'SELECT public.remove_favourite_business(904)', 'D07 allowed: unpinning a closed business');
UPDATE public.business SET closed_at = NULL WHERE id IN (903, 904);

-- D08: an unpaid business still appears, marked as not taking orders (SUBSCRIPTION RULE)
ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_immutable;
UPDATE public.business_subscription SET starts_at = now() - interval '2 months', expire_at = now() - interval '1 month' WHERE id_business = 902;
ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_immutable;
UPDATE public.business SET subscribed_until = now() - interval '1 month' WHERE id = 902;
SELECT is(atk.val(atk.cust(:'c1'), $$SELECT public.search_businesses('clinic', NULL, NULL, NULL, NULL, 0) -> 'results' -> 0 -> 'takes_orders'$$),
  'false'::jsonb, 'D08 an unpaid business appears with "not taking orders"');
SELECT is(atk.val(atk.cust(:'c1'), $$SELECT public.search_businesses('grill', NULL, NULL, NULL, NULL, 0) -> 'results' -> 0 -> 'takes_orders'$$),
  'true'::jsonb, 'D08 a paid one takes orders');

-- D09: who may search, and bad values
SELECT atk.refused(atk.anon(), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)', '42501', 'D09 a visitor who is not signed in cannot search');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)', 'NO_PERMISSION', 'D09 a POS staff login');
SELECT atk.refused(atk.cust(:'c1'), x, c, 'D09 refused: ' || x) FROM (VALUES
  ('SELECT public.search_businesses(repeat(''x'', 101), NULL, NULL, NULL, NULL, 0)', 'INVALID_VALUE'),
  ('SELECT public.search_businesses(NULL, ''bank'', NULL, NULL, NULL, 0)', 'INVALID_VALUE'),
  ('SELECT public.search_businesses(NULL, NULL, 424242, NULL, NULL, 0)', 'NOT_FOUND'),
  ('SELECT public.search_businesses(NULL, NULL, NULL, 36.19, NULL, 0)', 'INVALID_VALUE'),
  ('SELECT public.search_businesses(NULL, NULL, NULL, 95, 44, 0)', 'INVALID_VALUE'),
  ('SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, -1)', 'INVALID_VALUE'),
  ('SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 10001)', 'INVALID_VALUE')) v(x, c);

-- D10: pages of 30
INSERT INTO public.business (id, organization_slug, email, name, id_business_type, timezone, sync_type)
SELECT 950 + i, 'atk-page-' || i, 'page' || i || '@atk.test', 'Zz Page ' || lpad(i::text, 2, '0'), 3, 'Asia/Baghdad', 'cloud'
  FROM generate_series(1, 31) i;
SELECT is(jsonb_array_length(atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0)') -> 'results'), 30,
  'D10 the first page has 30');
SELECT is(atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 0) -> ''has_more'''), 'true'::jsonb, 'D10 and says more follow');
SELECT is(pg_temp.names(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 30)'), 'Zz Page 27, Zz Page 28, Zz Page 29, Zz Page 30, Zz Page 31',
  'D10 the second page continues in the same order');
SELECT is(atk.val(atk.cust(:'c1'), 'SELECT public.search_businesses(NULL, NULL, NULL, NULL, NULL, 30) -> ''has_more'''), 'false'::jsonb, 'D10 and is the last');

-- D11 (A): pins are private: no business and no other customer reads them; no login writes them straight
SELECT atk.allowed(atk.cust(:'c1'), 'SELECT public.add_favourite_business(901)', 'D11 setup: c1 pins Riva Grill');
SELECT is(atk.run(atk.owner(901), 'SELECT count(*) FROM public.customer_favourite_business'), '42501', 'D11 the business cannot see who pinned it');
SELECT is(atk.run(atk.cust(:'c1'), 'SELECT count(*) FROM public.customer_favourite_business'), '42501', 'D11 the customer reads pins only through search');
SELECT is(atk.run(atk.cust(:'c2'), format($$INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (%L, 902)$$, :'c1')), '42501',
  'D11 a customer cannot write a pin straight (not even someone else''s)');
SELECT is(atk.run(atk.cust(:'c1'), 'DELETE FROM public.customer_favourite_business'), '42501', 'D11 nor delete one straight');

-- D12: unpinning is the caller's own row only
SELECT atk.refused(atk.cust(:'c2'), 'SELECT public.remove_favourite_business(901)', 'NOT_FOUND', 'D12 c2 cannot unpin c1''s pin');
SELECT atk.allowed(atk.cust(:'c1'), 'SELECT public.remove_favourite_business(901)', 'D12 allowed: c1 unpins');
SELECT atk.refused(atk.cust(:'c1'), 'SELECT public.remove_favourite_business(901)', 'NOT_FOUND', 'D12 unpinning twice (another phone already did)');
SELECT atk.refused(atk.cust(:'c1'), 'SELECT public.add_favourite_business(424242)', 'NOT_FOUND', 'D12 pinning a business that does not exist');
SELECT atk.refused(atk.anon(), 'SELECT public.add_favourite_business(901)', '42501', 'D12 a visitor who is not signed in cannot pin');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.add_favourite_business(901)', 'NO_PERMISSION', 'D12 a POS staff login cannot pin');

-- D13: deleting the account deletes the pins (CUSTOMER ACCOUNT DELETION RULE)
SELECT 'dddddddd-0000-4000-8000-0000000000f1'::uuid AS cf \gset
SELECT atk.allowed(atk.cust(:'cf'), $$SELECT public.register_customer('Lana', 'lana')$$, 'D13 setup: Lana signs up');
SELECT atk.allowed(atk.cust(:'cf'), 'SELECT public.add_favourite_business(902)', 'D13 setup: Lana pins Riva Clinic');
SELECT atk.allowed(atk.cust(:'cf'), 'SELECT public.delete_customer_account()', 'D13 Lana deletes her account');
SELECT is((SELECT count(*) FROM public.customer_favourite_business WHERE id_customer = :'cf'), 0::bigint, 'D13 her pins are gone');
SELECT atk.refused(atk.cust(:'cf'), 'SELECT public.add_favourite_business(902)', 'CUSTOMER_INACTIVE', 'D13 a deleted account cannot pin again');

-- D14: the table refuses bad rows written past the functions
SELECT is(pg_temp.direct(x), c, 'D14 the table refuses: ' || x) FROM (VALUES
  ('INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (''dddddddd-0000-4000-8000-00000000ffff'', 901)', '23503'),
  (format('INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (%L, 424242)', :'c1'), '23503'),
  (format('INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (%L, 901), (%L, 901)', :'c1', :'c1'), '23505'),
  (format('INSERT INTO public.customer_favourite_business (id_customer, id_business) VALUES (%L, 901)', :'c1'), 'saved')) v(x, c);

-- D15 (D): a visitor who is not signed in looks at a business by its link, and sees its menu
SELECT is(atk.val(atk.anon(), $$SELECT public.get_business('atk-rest') -> 'name'$$), '"Riva Grill"'::jsonb, 'D15 allowed: a visitor opens a link');
SELECT is(atk.val(atk.anon(), $$SELECT public.get_business('atk-rest') -> 'location' -> 'city' -> 'name_en'$$), '"Erbil"'::jsonb,
  'D15 with where it is');
SELECT ok(jsonb_array_length(atk.val(atk.anon(), 'SELECT public.get_menu(901)')) >= 1, 'D15 and its menu, before signing in');
SELECT is(atk.run(atk.anon(), 'SELECT count(*) FROM public.product'), '42501', 'D15 but no table');
SELECT atk.refused(atk.anon(), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway')$$, '42501',
  'D15 and ordering still needs an account');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.get_business('atk-rest')$$, 'NO_PERMISSION', 'D15 a POS staff login is still not a customer');

SELECT * FROM finish();
ROLLBACK;

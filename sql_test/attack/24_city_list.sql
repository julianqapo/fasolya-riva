-- sql_test/attack/24_city_list.sql — CITY LIST RULE (0116, cloud): the country and city lists are complete, readable by
-- signed-in logins only, written by nobody, and their tables refuse a bad row written straight into them
-- (DATABASE IS THE GATE RULE, categories D, E, G).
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

-- K01: the lists the owner asked for are there, each town in a country of the list
SELECT is((SELECT string_agg(code, ',' ORDER BY code) FROM public.country), 'CA,IQ,SA', 'K01 the countries: Canada, Iraq, Saudi Arabia');
SELECT ok((SELECT count(*) FROM public.city) >= 1900, 'K01 about 2,000 towns are listed');
SELECT ok((SELECT count(*) FROM public.city c JOIN public.country k ON k.id = c.id_country WHERE k.code = 'IQ') >= 150, 'K01 Iraq has its towns');
SELECT ok(EXISTS (SELECT 1 FROM public.city WHERE name_en = 'Erbil' AND name_ar = 'أربيل' AND province_en = 'Erbil Governorate'),
  'K01 Erbil, with its Arabic name and province');
SELECT ok(EXISTS (SELECT 1 FROM public.city WHERE name_en = 'Toronto') AND EXISTS (SELECT 1 FROM public.city WHERE name_en = 'Riyadh'),
  'K01 Toronto and Riyadh');
SELECT is((SELECT count(*) FROM public.city WHERE name_ar !~ '[؀-ۿ]' OR name_ku !~ '[؀-ۿ]'), 0::bigint,
  'K01 every Arabic and Kurdish name is in Arabic script (no Latin text under the Arabic name)');
SELECT is((SELECT count(*) FROM public.city WHERE name_en ~ '[‎‏‪-‮⁦-⁩]'
            OR province_ar ~ '[‎‏‪-‮⁦-⁩]' OR name_ar ~ '[‎‏‪-‮⁦-⁩]'), 0::bigint,
  'K01 no name carries an invisible direction mark (it breaks search and RTL display)');

-- K02: signed-in logins read the lists; anon reads nothing (D02 covers every table)
SELECT ok(atk.q(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.city') ~ '^[0-9]+$', 'K02 a customer reads the city list');
SELECT ok(atk.q(atk.staff(901, 5002), 'SELECT count(*) FROM public.country') ~ '^[0-9]+$', 'K02 any staff member reads the country list');
SELECT is(atk.run(atk.anon(), 'SELECT count(*) FROM public.city'), '42501', 'K02 anon cannot read the city list');

-- K03: no login writes them (RPC ONLY RULE): not even the owner
SELECT is(atk.run(atk.owner(901), x), '42501', 'K03 the owner writes a list straight: ' || x) FROM unnest(ARRAY[
  $$INSERT INTO public.city (id, id_country, name_en, latitude, longitude) VALUES (1, 99237, 'My town', 36, 44)$$,
  $$UPDATE public.city SET latitude = 0 WHERE name_en = 'Erbil'$$,
  $$DELETE FROM public.city WHERE name_en = 'Erbil'$$,
  $$UPDATE public.country SET name_en = 'X' WHERE code = 'IQ'$$,
  $$INSERT INTO public.country (id, code, name_en) VALUES (1, 'XX', 'X')$$]) x;
SELECT is(atk.run(atk.cust(atk.c(1)), $$UPDATE public.city SET name_en = 'X' WHERE name_en = 'Erbil'$$), '42501', 'K03 a customer renames a town');

-- K04: the tables themselves refuse a bad row written past every function (the strongest writer)
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, latitude, longitude) VALUES (1, 424242, 'Nowhere', 1, 1)$$),
  '23503', 'K04 a town in a country that is not on the list');
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, latitude, longitude) VALUES (1, 99237, 'Far', 91, 44)$$),
  '23514', 'K04 a map point off the globe');
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, latitude, longitude) VALUES (1, 99237, ' ', 36, 44)$$),
  '23514', 'K04 a blank English name');
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, name_ar, latitude, longitude) VALUES (1, 99237, 'A', '  ', 36, 44)$$),
  '23514', 'K04 a blank Arabic name (empty is NULL, never spaces)');
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, latitude, longitude, population) VALUES (1, 99237, 'A', 36, 44, -5)$$),
  '23514', 'K04 a negative population');
SELECT is(pg_temp.direct($$INSERT INTO public.country (id, code, name_en) VALUES (1, 'iq', 'Lower')$$), '23514', 'K04 a country code that is not 2 capitals');
SELECT is(pg_temp.direct($$INSERT INTO public.country (id, code, name_en) VALUES (1, 'IQ', 'Twice')$$), '23505', 'K04 a country listed twice');
SELECT is(pg_temp.direct($$DELETE FROM public.country WHERE code = 'IQ'$$), '23503', 'K04 a country with towns cannot be removed');
SELECT is(pg_temp.direct($$INSERT INTO public.city (id, id_country, name_en, latitude, longitude) VALUES (1, 99237, 'Allowed', 36.19, 44.01)$$),
  'saved', 'K04 allowed: a good town (what a later migration adds)');

SELECT * FROM finish();
ROLLBACK;

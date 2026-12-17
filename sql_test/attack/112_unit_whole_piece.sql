-- sql_test/attack/112_unit_whole_piece.sql — UNIT RULE (0366, 0367; owner, 2026-12-16): the units
-- are piece, kilo and litre only. Piece is whole numbers only, refused in the database
-- (QUANTITY_WHOLE); kilo and litre keep fractions; portion, tray, gram and millilitre are gone
-- (refused at creation, on edit and on a supplier's paper); no unit chosen means piece. What 0366
-- does to products that already exist: sql_test/unit_conversion.sh.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
-- UW01 a piece product sold in a fraction is refused and saves nothing
-- (product 5000 is Cola, piece, in business 901; product 5001 is a prepared dish)
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1.5}]')$$,
  'QUANTITY_WHOLE', 'UW01 1.5 pieces on a bill is refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":0.001}]')$$,
  'QUANTITY_WHOLE', 'UW01 0.001 of a piece is refused');
-- UW02 whole pieces still sell
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1}]')$$,
  'UW02 allowed: 1 piece');
-- UW03 a fraction straight into the tables is refused too (the database, not only the functions)
SELECT throws_ok($$INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity)
  VALUES (901, 5000, 5000, 1.5)$$, NULL, NULL, 'UW03 a fractional piece line straight into the table');
-- UW04 no unit chosen at creation means piece; portion and tray are refused
SELECT is((atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW dish","ar":"-","syr":"-","ku":"-"}', NULL)$$) ->> 'id')::bigint > 0, true, 'UW04 allowed: no unit chosen');
SELECT is((SELECT unit::text FROM public.product WHERE id_business = 901 AND name ->> 'en' = 'UW dish'),
  'piece', 'UW04 it became piece');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW portion","ar":"-","syr":"-","ku":"-"}', 'portion')$$, 'INVALID_VALUE', 'UW04 portion is refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW tray","ar":"-","syr":"-","ku":"-"}', 'tray')$$, 'INVALID_VALUE', 'UW04 tray is refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW gram","ar":"-","syr":"-","ku":"-"}', 'g')$$, 'INVALID_VALUE', 'UW04 gram is refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW millilitre","ar":"-","syr":"-","ku":"-"}', 'ml')$$, 'INVALID_VALUE', 'UW04 millilitre is refused');
SELECT is((atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000,
  '{"en":"UW rice dish","ar":"-","syr":"-","ku":"-"}', 'kg')$$) ->> 'id')::bigint > 0, true, 'UW04 allowed: kilo');
-- UW06 a dead unit cannot be set on edit either (product 5000 is Cola, piece)
SELECT atk.refused(atk.owner(901), $$SELECT public.update_product(5000, 5000,
  '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'portion', false, true, false)$$,
  'INVALID_VALUE', 'UW06 portion cannot be set on edit');
SELECT atk.refused(atk.owner(901), $$SELECT public.update_product(5000, 5000,
  '{"en":"Cola","ar":"-","syr":"-","ku":"-"}', 'g', false, true, false)$$,
  'INVALID_VALUE', 'UW06 gram cannot be set on edit');
-- UW07 a supplier's paper cannot make a dead-unit product; kilo takes a fraction
SELECT atk.refused(atk.owner(901), $$SELECT public.receive_stock_lines(gen_random_uuid(), 5000,
  '[{"name":{"en":"UW flour","ar":"-","syr":"-","ku":"-"},"id_menu":5000,"unit":"g","quantity":500,"total":1000}]')$$,
  'INVALID_VALUE', 'UW07 gram on a supplier paper is refused');
SELECT is((atk.val(atk.owner(901), $$SELECT public.receive_stock_lines(gen_random_uuid(), 5000,
  '[{"name":{"en":"UW flour","ar":"-","syr":"-","ku":"-"},"id_menu":5000,"unit":"kg","quantity":1.5,"total":1000}]')$$)
  -> 'batches' -> 0 ->> 'id_product')::bigint > 0, true, 'UW07 allowed: 1.5 kilo on a supplier paper');
SELECT is(atk.drift(), '', 'UW05 every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

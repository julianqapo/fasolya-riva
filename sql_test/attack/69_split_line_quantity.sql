-- sql_test/attack/69_split_line_quantity.sql — SPLIT-PRINTING RULE (0249): a sale taken from two batches is a parent row
-- (the first batch's part) and a child row per other batch, and only the parent goes to the printer. The ticket must show
-- the full quantity, the parent's own plus its children's, as the bill charges. Fails before 0249: fn_print_jobs gave the
-- parent's own quantity, so 4 colas taken as 1 + 3 printed "Cola × 1".
-- Guard SL02: no function that reads only parent lines and hands out a quantity forgets the children.
-- Restaurant 901: cola batches 5001 (3, expires tomorrow, so taken first) and 5000 (7); setup's two colas left 1 in 5001.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Bar printer', 80)$$) ->> 'id')::bigint AS bar \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :bar), 'SL01 setup: the cola''s section prints on the bar printer');

-- SL01 4 colas: 1 from batch 5001, 3 from batch 5000
SELECT atk.allowed(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":4}]')$$,
  'SL01 setup: the owner sends 4 colas');
SELECT max(id) AS line FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL \gset
SELECT is((SELECT array_agg(quantity::int ORDER BY id) FROM public.reservation_order WHERE id_business = 901 AND (id = :line OR parent_order_id = :line)),
  ARRAY[1, 3], 'SL01 setup: the line is split over the two batches, 1 + 3');
SELECT is((SELECT (l ->> 'quantity')::numeric FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b,
                  jsonb_array_elements(b -> 'lines') l WHERE (l ->> 'id')::bigint = :line), 4::numeric,
  'SL01 the bar''s ticket says 4, as the bill charges (before 0249: 1)');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b, jsonb_array_elements(b -> 'lines') l
            WHERE (l ->> 'id')::bigint IN (SELECT id FROM public.reservation_order WHERE id_business = 901 AND parent_order_id = :line)), 0::bigint,
  'SL01 the children never print on their own');
SELECT is((SELECT (l ->> 'quantity')::numeric FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b,
                  jsonb_array_elements(b -> 'lines') l WHERE (l ->> 'id')::bigint = (SELECT min(id) FROM public.reservation_order
                    WHERE id_business = 901 AND id_reservation = 5001 AND parent_order_id IS NULL)), 1::numeric,
  'SL01 a line from one batch keeps its own quantity');
SELECT is(atk.drift(), '', 'SL01 every cache still matches its rows');

-- SL02 guard: a function that reads only parent lines (parent_order_id IS NULL) and hands out a 'quantity' adds the children
-- (parent_order_id = …), so a new screen or ticket cannot show the first batch's part alone again
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosrc ~* 'parent_order_id\s+IS\s+NULL' AND p.prosrc ~ '''quantity'''
              AND p.prosrc !~* 'parent_order_id\s*=\s*'), NULL,
  'SL02 no function hands out a split line''s quantity without its children');

SELECT * FROM finish();
ROLLBACK;

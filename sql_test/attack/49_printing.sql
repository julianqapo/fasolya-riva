-- sql_test/attack/49_printing.sql — printing (0177, 0178, PRINT TICKET RULE): what the print worker reads next
-- (fn_print_jobs, through list_print_jobs on the shop PC or list_print_jobs_cloud in cloud mode), and the staff screens'
-- "Printer problem" (list_print_problems). Only the business's active PC reads the jobs, only its own business's; every
-- staff member of the business sees its print problems, nobody else; a section with no printer is never a problem; marked
-- printed, a line leaves both.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
-- a waiter's send on an open bill of 901, to the kitchen section, which prints on "Kitchen printer"
SELECT min(id) AS bill FROM public.reservation WHERE id_business = 901 AND NOT is_discharged \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":2,"note":"no onion"}]'')', :bill),
  'P01 setup: an order is sent');
INSERT INTO public.menu_printer (id_business, id_menu, printer_name) VALUES (901, 5000, 'Kitchen printer') ON CONFLICT DO NOTHING;
SELECT array_agg(id) AS lines FROM public.reservation_order WHERE id_business = 901 AND NOT is_printed AND parent_order_id IS NULL \gset

-- P01 the PC reads the bill to print, each line with its printers, note and quantity
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b, jsonb_array_elements(b -> 'lines') l
                   WHERE (b ->> 'id_reservation')::bigint = :bill AND l -> 'printers' ? 'Kitchen printer' AND l ->> 'note' = 'no onion'
                     AND (l ->> 'quantity')::numeric > 0 AND l -> 'product' ? 'en'), 'P01 the ticket''s lines, with their printer');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b, jsonb_array_elements(b -> 'lines') l
            WHERE NOT EXISTS (SELECT 1 FROM public.reservation_order o WHERE o.id_business = 901 AND o.id = (l ->> 'id')::bigint)), 0::bigint,
  'P01 only 901''s lines');
-- P02 nobody else reads them
SELECT is(atk.run(r, 'SELECT public.list_print_jobs_cloud()'), c, 'P02 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated']) r, unnest(ARRAY['public.fn_print_jobs(bigint)', 'public.list_print_jobs(bigint)']) f
            WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'P02 the jobs by business id are never a login''s');

-- P03 the staff screens: not a problem in its first minute; then "didn't print"
SELECT is((atk.val(atk.staff(901, 5003), 'SELECT public.list_print_problems()') -> 'bills') @> jsonb_build_array(jsonb_build_object('id_reservation', :bill)),
  false, 'P03 just sent: not late yet');
UPDATE public.reservation_order SET created_at = now() - interval '2 minutes' WHERE id_business = 901 AND id = ANY (:'lines'::bigint[]);
SELECT ok((atk.val(atk.staff(901, 5003), 'SELECT public.list_print_problems()') -> 'bills') @> jsonb_build_array(jsonb_build_object('id_reservation', :bill)),
  'P03 a minute without printing: every staff member sees it');
SELECT is(atk.val(atk.owner(902), 'SELECT public.list_print_problems()') ->> 'total', '0', 'P03 another business sees none of it');
SELECT is(atk.run(r, 'SELECT public.list_print_problems()'), c, 'P03 refused: ' || d)
  FROM (VALUES (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'), (:'pc'::jsonb, 'NO_PERMISSION', 'the PC')) v(r, c, d);
-- P04 a section with no printer prints nowhere on purpose: never a problem
DELETE FROM public.menu_printer WHERE id_business = 901 AND id_menu = 5000;
SELECT is((atk.val(atk.staff(901, 5003), 'SELECT public.list_print_problems()') -> 'bills') @> jsonb_build_array(jsonb_build_object('id_reservation', :bill)),
  false, 'P04 no printer for its section: not a problem (the Printers page says so)');
INSERT INTO public.menu_printer (id_business, id_menu, printer_name) VALUES (901, 5000, 'Kitchen printer');
-- P05 printed: it leaves the jobs and the problems
SELECT atk.allowed(:'pc', format('SELECT public.mark_lines_printed_cloud(%L::bigint[])', :'lines'), 'P05 the PC marks them after the printer took them');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b WHERE (b ->> 'id_reservation')::bigint = :bill),
  0::bigint, 'P05 not printed again');
SELECT is((atk.val(atk.staff(901, 5003), 'SELECT public.list_print_problems()') -> 'bills') @> jsonb_build_array(jsonb_build_object('id_reservation', :bill)),
  false, 'P05 no longer a problem');
-- P06 reads only
CREATE TEMP TABLE pfp AS SELECT atk.fp() AS v;
SELECT atk.allowed(:'pc', 'SELECT public.list_print_jobs_cloud()', 'P06 a read');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.list_print_problems()', 'P06 a read');
SELECT is(atk.fp(), (SELECT v FROM pfp), 'P06 nothing changed');

SELECT * FROM finish();
ROLLBACK;

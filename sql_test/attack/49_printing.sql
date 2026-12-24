-- sql_test/attack/49_printing.sql — printing (0177, 0178, PRINT TICKET RULE): what the print worker reads next
-- (fn_print_jobs, through list_print_jobs on the shop PC or list_print_jobs_cloud in cloud mode), and the staff screens'
-- "Printer problem" (list_print_problems). Only the business's active PC reads the jobs, only its own business's; every
-- staff member of the business sees its print problems, nobody else; a section with no printer is never a problem; marked
-- printed, a line leaves both. A dish whose section has no printer is never on the list, so it never holds back the others
-- (0201).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
-- a waiter's send on an open bill of 901, to the kitchen section, which prints on "Kitchen printer"
SELECT min(id) AS bill FROM public.reservation WHERE id_business = 901 AND NOT is_discharged \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":2,"note":"no onion"}]'')', :bill),
  'P01 setup: an order is sent');
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Kitchen printer', 58)$$) ->> 'id')::bigint AS kitchen_printer \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :kitchen_printer), 'P01 setup: the kitchen prints on it');
SELECT array_agg(id) AS lines FROM public.reservation_order WHERE id_business = 901 AND NOT is_printed AND parent_order_id IS NULL \gset

-- P01 the PC reads the bill to print, each line with its printers, note and quantity
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b, jsonb_array_elements(b -> 'lines') l
                   WHERE (b ->> 'id_reservation')::bigint = :bill AND l -> 'printers' = '[{"hardware_id":"net:00:11:62:aa:bb:01","name":"Kitchen printer","paper_mm":58,"print_cancelled":true}]'::jsonb AND l ->> 'note' = 'no onion'
                     AND (l ->> 'quantity')::numeric > 0 AND l -> 'product' ? 'en'), 'P01 the ticket''s lines, with their printer, its number and its paper');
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
INSERT INTO public.menu_printer (id_business, id_menu, id_printer) VALUES (901, 5000, :kitchen_printer);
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

-- P07 (0201) a dish whose section has no printer never holds the others back. Before 0201 it stayed "not printed" for good,
-- and the list (then the 20 oldest bills with such a dish) was those 20 bills forever: table 21's grill never printed.
SELECT (atk.val(atk.owner(901), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Cold drinks","ar":"-","syr":"-","ku":"-"}')$$) ->> 'id')::bigint AS drinks \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.create_product(gen_random_uuid(), %s, '{"en":"Pepsi","ar":"-","syr":"-","ku":"-"}', 'piece')$$,
  :drinks)) ->> 'id')::bigint AS pepsi \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_price(%s, 1000)', :pepsi), 'P07 setup: the Pepsi has a price');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_prep_cost(%s, 300)', :pepsi), 'P07 setup: and a cost');
-- 20 takeaways, each a Dish (kitchen, which has a printer) and a Pepsi (no printer); the kitchen printed every Dish
SELECT count(atk.val(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5001,"quantity":1},{"id_product":%s,"quantity":1}]')$$,
  atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation', :pepsi))) AS sent
  FROM generate_series(1, 20) \gset
SELECT is(:sent::bigint, 20::bigint, 'P07 setup: 20 takeaways sent');
UPDATE public.reservation_order SET created_at = now() - interval '10 minutes' WHERE id_business = 901 AND NOT is_printed;   -- older than table 21
SELECT array_agg(id) AS kitchen FROM public.reservation_order WHERE id_business = 901 AND NOT is_printed AND parent_order_id IS NULL AND id_menu = 5000 \gset
SELECT atk.allowed(:'pc', format('SELECT public.mark_lines_printed_cloud(%L::bigint[])', :'kitchen'), 'P07 setup: the kitchen printed its dishes');
-- the 21st order: a grill for the kitchen
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS bill21 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5001,"quantity":1}]')$$, :bill21), 'P07 setup: the 21st order');
SELECT ok(EXISTS (SELECT 1 FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b WHERE (b ->> 'id_reservation')::bigint = :bill21),
  'P07 the 21st order prints, though 20 older bills still hold a Pepsi no printer prints');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()')) b, jsonb_array_elements(b -> 'lines') l
            WHERE l -> 'printers' = '[]'::jsonb), 0::bigint, 'P07 a dish with no printer is never on the list');
-- P11 (0217) one printer that is off never holds the others back: every bill still to print is on the list, not only the 20
-- oldest. Before 0217, 20 bills stuck on the bar's empty printer were the whole list, and the kitchen got nothing new.
SELECT count(atk.val(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5001,"quantity":1}]')$$,
  atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation'))) AS stuck
  FROM generate_series(1, 25) \gset
SELECT is(:stuck::bigint, 25::bigint, 'P11 setup: 25 more takeaways sent, none printed');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()'))),
  (SELECT count(DISTINCT o.id_reservation) FROM public.reservation_order o WHERE o.id_business = 901 AND NOT o.is_printed AND o.parent_order_id IS NULL
     AND EXISTS (SELECT 1 FROM public.menu_printer mp WHERE mp.id_business = 901 AND mp.id_menu = o.id_menu)), 'P11 all of them are on the list');
SELECT cmp_ok((SELECT count(*) FROM jsonb_array_elements(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()'))), '>', 20::bigint, 'P11 also past the 20th');
-- P08 (0201) a printer removed while a dish waits: that dish leaves the list, the others still print
DELETE FROM public.menu_printer WHERE id_business = 901 AND id_menu = 5000;
SELECT is(atk.val(:'pc', 'SELECT public.list_print_jobs_cloud()'), '[]'::jsonb, 'P08 no printer left: nothing to print, nothing stuck');
INSERT INTO public.menu_printer (id_business, id_menu, id_printer) VALUES (901, 5000, :kitchen_printer);
-- P09 (0201) the 7 am step that marks closed bills' lines printed is never a login's
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_local_server']) r
            WHERE has_function_privilege(r, 'public.fn_mark_closed_bills_printed(bigint)', 'EXECUTE')), 0::bigint,
  'P09 fn_mark_closed_bills_printed: no login may call it');

-- P10 the time on the ticket: the PC reads its own business's time zone, the only one it is shown
SELECT is(atk.val(:'pc', 'SELECT jsonb_agg(jsonb_build_array(id, timezone)) FROM public.business'),
  (SELECT jsonb_build_array(jsonb_build_array(id, timezone)) FROM public.business WHERE id = 901), 'P10 its own business''s time zone, no other business''s');

SELECT * FROM finish();
ROLLBACK;

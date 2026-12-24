-- sql_test/attack/101_cancel_ticket.sql — CANCEL TICKET RULE (0337): a dish cancelled after its ticket printed prints a
-- "cancelled" ticket on its section's printers while the business's one switch is on (on by default). The cancel trigger
-- decides at the moment of cancelling; fn_print_jobs lists the waiting ones (cancel_ticket); mark_lines_printed clears them.
-- Nothing waits for a dish cancelled before it printed, nor while the switch was off (turning it on later prints no old
-- cancellation). Only manage_printers switches it, for its own business only; the table refuses a waiting ticket on a line
-- that is not cancelled. Categories C (permission), B (business), S (state), D (direct write), M (modes: a new printer).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset
SELECT min(id) AS bill FROM public.reservation WHERE id_business = 901 AND NOT is_discharged \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Kitchen printer', 80)$$) ->> 'id')::bigint AS kitchen \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_menu_printer(5000, %s)', :kitchen), 'C00 setup: the kitchen prints on it');
CREATE FUNCTION pg_temp.send() RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v bigint;
BEGIN
  PERFORM atk.allowed(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')',
    (SELECT min(id) FROM public.reservation WHERE id_business = 901 AND NOT is_discharged)), 'C00 setup: a grill is sent');
  SELECT max(id) INTO v FROM public.reservation_order WHERE id_business = 901 AND parent_order_id IS NULL;
  RETURN v;
END $f$;
CREATE FUNCTION pg_temp.job(p_line bigint) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT l FROM jsonb_array_elements(atk.val(current_setting('atk.pc')::jsonb, 'SELECT public.list_print_jobs_cloud()')) b,
                jsonb_array_elements(b -> 'lines') l WHERE (l ->> 'id')::bigint = p_line $f$;
SELECT set_config('atk.pc', :'pc', true);

-- S01 a new printer prints cancellations (the default); the Printers page says the switch is on
SELECT is((SELECT print_cancelled FROM public.printer WHERE id_business = 901 AND id = :kitchen), true, 'S01 a new printer: on');
SELECT is(atk.val(atk.owner(901), $$SELECT public.list_printers('name', false, 0)$$) -> 'print_cancelled', 'true'::jsonb, 'S01 the switch reads on');

-- S02 sent, printed, then cancelled on the open bill: a "cancelled" ticket waits for the kitchen printer
SELECT pg_temp.send() AS l1 \gset
SELECT is(pg_temp.job(:l1) ->> 'cancel_ticket', 'false', 'S02 just sent: an ordinary ticket');
SELECT atk.allowed(:'pc', format('SELECT public.mark_lines_printed_cloud(ARRAY[%s]::bigint[])', :l1), 'S02 setup: the kitchen printed it');
SELECT is(pg_temp.job(:l1), NULL, 'S02 printed: nothing waits');
SELECT atk.allowed(atk.owner(901), format('SELECT public.cancel_order_line(%s, false)', :l1), 'S02 the table cancels the grill');
SELECT is((SELECT is_cancel_printed FROM public.reservation_order WHERE id_business = 901 AND id = :l1), false, 'S02 a "cancelled" ticket waits');
SELECT ok(pg_temp.job(:l1) ->> 'cancel_ticket' = 'true' AND pg_temp.job(:l1) ->> 'cancelled' = 'false'
          AND pg_temp.job(:l1) -> 'printers' @> jsonb_build_array(jsonb_build_object('hardware_id', 'net:00:11:62:aa:bb:01')),
  'S02 listed as a cancel ticket, for the kitchen printer');
SELECT atk.allowed(:'pc', format('SELECT public.mark_lines_printed_cloud(ARRAY[%s]::bigint[])', :l1), 'S02 the printer took it');
SELECT is(pg_temp.job(:l1), NULL, 'S02 marked: it prints once');
SELECT is((SELECT is_cancel_printed FROM public.reservation_order WHERE id_business = 901 AND id = :l1), true, 'S02 cleared');

-- S03 cancelled before it printed: the kitchen never saw it, nothing waits (only marked, as before)
SELECT pg_temp.send() AS l2 \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.cancel_order_line(%s, false)', :l2), 'S03 cancelled before printing');
SELECT is((SELECT is_cancel_printed FROM public.reservation_order WHERE id_business = 901 AND id = :l2), true, 'S03 no cancel ticket');
SELECT is(pg_temp.job(:l2) ->> 'cancelled', 'true', 'S03 listed only to be marked');
-- S03b (0405) each printer of a listed line says whether it prints cancellations: the worker's own "Cancelled" ticket (a dish
-- cancelled after its ticket printed but before it could be marked) goes only to a printer with the switch on
SELECT is(pg_temp.job(:l2) -> 'printers' -> 0 -> 'print_cancelled', 'true'::jsonb, 'S03b the kitchen printer prints cancellations');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_print_cancelled(false)', 'S03b setup: the switch off');
SELECT is(pg_temp.job(:l2) -> 'printers' -> 0 -> 'print_cancelled', 'false'::jsonb, 'S03b off: the list says so, and the line is still listed to be marked');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_print_cancelled(true)', 'S03b setup: on again');

-- C01 only manage_printers switches it; nobody else, and never by a business id
SELECT is(atk.run(r, 'SELECT public.set_print_cancelled(false)'), c, 'C01 refused: ' || d)
  FROM (VALUES (atk.staff(901, 5002), 'NO_PERMISSION', 'staff without manage_printers'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'),
               (atk.anon(), '42501', 'anon'), (:'pc'::jsonb, 'NO_PERMISSION', 'the PC')) v(r, c, d);
SELECT is(atk.run(atk.owner(901), 'SELECT public.set_print_cancelled(NULL)'), 'INVALID_VALUE', 'C01 on or off must be given');
SELECT is((SELECT bool_and(print_cancelled) FROM public.printer WHERE id_business = 901), true, 'C01 nothing changed');

-- B01 switched off: every printer of 901, none of 902's
SELECT (atk.val(atk.owner(902), $$SELECT public.set_printer('net:00:11:62:aa:bb:01', 'Kitchen', 80)$$) ->> 'id')::bigint AS other \gset
SELECT is(atk.val(atk.owner(901), 'SELECT public.set_print_cancelled(false)') ->> 'print_cancelled', 'false', 'B01 switched off');
SELECT is((SELECT bool_or(print_cancelled) FROM public.printer WHERE id_business = 901), false, 'B01 every printer of the business');
SELECT is((SELECT print_cancelled FROM public.printer WHERE id_business = 902 AND id = :other), true, 'B01 another business''s untouched');
SELECT is(atk.val(atk.owner(901), $$SELECT public.list_printers('name', false, 0)$$) -> 'print_cancelled', 'false'::jsonb, 'B01 the switch reads off');
SELECT ok(EXISTS (SELECT 1 FROM public.log WHERE id_business = 901 AND table_name = 'printer' AND record_id = :kitchen
                    AND details ->> 'print_cancelled' = 'false'), 'B01 the change history says who switched it');

-- S04 off: a dish cancelled after printing waits for nothing, and switching on later never prints it
SELECT pg_temp.send() AS l3 \gset
SELECT atk.allowed(:'pc', format('SELECT public.mark_lines_printed_cloud(ARRAY[%s]::bigint[])', :l3), 'S04 setup: printed');
SELECT atk.allowed(atk.owner(901), format('SELECT public.cancel_order_line(%s, true)', :l3), 'S04 cancelled while off');
SELECT is((SELECT is_cancel_printed FROM public.reservation_order WHERE id_business = 901 AND id = :l3), true, 'S04 nothing waits');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_print_cancelled(true)', 'S04 switched on again');
SELECT is(pg_temp.job(:l3), NULL, 'S04 an old cancellation never prints');

-- M01 a printer named later takes the business's choice
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_print_cancelled(false)', 'M01 setup: off');
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:02', 'Bar printer', 80)$$) ->> 'id')::bigint AS bar \gset
SELECT is((SELECT print_cancelled FROM public.printer WHERE id_business = 901 AND id = :bar), false, 'M01 the new printer is off too');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_print_cancelled(true)', 'M01 setup: on');

-- D01 the table refuses a waiting "cancelled" ticket on a line still on the bill, past every function
SELECT pg_temp.send() AS l4 \gset
SELECT throws_ok(format('UPDATE public.reservation_order SET is_cancel_printed = false WHERE id_business = 901 AND id = %s', :l4),
  '23514', NULL, 'D01 refused: a line not cancelled never waits for a cancel ticket');
SELECT is(atk.run(r, format('UPDATE public.reservation_order SET is_cancel_printed = true WHERE id_business = 901 AND id = %s', :l1)), '42501', 'D01 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff with every permission')) v(r, d);

SELECT * FROM finish();
ROLLBACK;

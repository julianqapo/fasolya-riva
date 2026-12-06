-- sql_test/attack/64_bill_printing.sql — BILL PRINT RULE (0241): one printer prints bills and receipts. Attacks: no
-- permission, another business's bill or printer, a second bills printer, a wait written straight into the table, a PC
-- that is not the business's, a wrong or old "since", a "Try again", and every login on the functions only the PC may call.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset

-- B01 only who manages printers chooses the bills printer; refused saves nothing
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true)$$, 'NO_PERMISSION', 'B01 the waiter, without manage_printers');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true)$$, 'NO_PERMISSION', 'B01 a customer');
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true)$$) ->> 'id')::bigint AS counter \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58)$$) ->> 'id')::bigint AS bar \gset
SELECT is((SELECT prints_bills FROM public.printer WHERE id_business = 901 AND id = :bar), false, 'B01 a new printer does not print bills unless asked');

-- B02 one bills printer: choosing another moves it; the table refuses a second one written straight in
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58, true)$$, 'B02 the bar printer prints bills now');
SELECT is((SELECT string_agg(name, ',') FROM public.printer WHERE id_business = 901 AND prints_bills), 'Bar', 'B02 ... and only it');
SELECT is((SELECT details FROM public.log WHERE id_business = 901 AND table_name = 'printer' AND record_id = :counter ORDER BY id DESC LIMIT 1),
  '{"prints_bills":{"old_value":true,"new_value":false}}'::jsonb, 'B02 the change history says the counter stopped');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58, true)$$, 'B02 a "Try again"');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901), :logs::bigint, 'B02 ... changes and logs nothing');
SELECT throws_ok(format('UPDATE public.printer SET prints_bills = true WHERE id_business = 901 AND id = %s', :counter), '23505', NULL,
  'B02 a second bills printer straight into the table');
SELECT atk.allowed(atk.owner(902), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58, true)$$, 'B02 902 has its own bills printer');
SELECT is((SELECT count(*) FROM public.printer WHERE id_business = 901 AND prints_bills), 1::bigint, 'B02 ... and 901 keeps its own');
SELECT atk.allowed(atk.owner(902), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58, false)$$, 'B02 902 stops again');

-- B03 the waits are the database's: no login writes or reads them, and the table refuses a wait in the wrong state
SELECT is(atk.run(atk.owner(901), 'UPDATE public.reservation SET bill_print_at = now() WHERE id = 5000'), '42501', 'B03 no login writes a wait');
SELECT is(atk.run(atk.owner(901), 'SELECT bill_print_at FROM public.reservation'), '42501', 'B03 no login reads one');
SELECT throws_ok('UPDATE public.reservation SET receipt_print_at = now() WHERE id_business = 901 AND id = 5000', '23514', NULL,
  'B03 a receipt waiting on an open bill');
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated']) r,
  unnest(ARRAY['public.fn_bill_prints(bigint)', 'public.list_bill_prints(bigint)', 'public.mark_bill_printed(bigint, bigint, timestamp with time zone)']) f
  WHERE has_function_privilege(r, f, 'EXECUTE')), 0::bigint, 'B03 what takes a business id is never a login''s');

-- B04 asked for: the bill waits; only 901's PC reads it
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.set_bill_request(5000, true)', 'B04 the waiter marks table 5 "wants bill"');
SELECT ok((SELECT bill_print_at IS NOT NULL FROM public.reservation WHERE id_business = 901 AND id = 5000), 'B04 the bill waits');
SELECT is((SELECT bill_print_at FROM public.reservation WHERE id_business = 902 AND id = 5000), NULL::timestamptz, 'B04 902''s bill with the same id does not');
SELECT atk.val(:'pc', 'SELECT public.list_bill_prints_cloud()') AS bp \gset
SELECT is(:'bp'::jsonb -> 'printer' ->> 'name', 'Bar', 'B04 the PC reads which printer prints it');
SELECT is((SELECT count(*) FROM jsonb_array_elements(:'bp'::jsonb -> 'bills')), 1::bigint, 'B04 ... and only 901''s waiting bill');
SELECT (:'bp'::jsonb -> 'bills' -> 0 ->> 'since') AS since \gset
SELECT is(atk.run(r, 'SELECT public.list_bill_prints_cloud()'), c, 'B04 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);

-- B05 cleared only by the PC, only for the time it printed, only once
SELECT is(atk.run(r, format('SELECT public.mark_bill_printed_cloud(5000, %L)', :'since')), c, 'B05 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.staff(901, 5001), 'NO_PERMISSION', 'staff'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'anon')) v(r, c, d);
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_printed_cloud(5000, %L::timestamptz - interval ''1 second'')', :'since')) ->> 'marked', '0',
  'B05 another time clears nothing (a newer ask prints again)');
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_printed_cloud(999999, %L)', :'since')) ->> 'marked', '0', 'B05 a bill that does not exist');
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_printed_cloud(NULL, NULL)')) ->> 'marked', '0', 'B05 nothing at all');
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_printed_cloud(5000, %L)', :'since')) ->> 'marked', '1', 'B05 printed: cleared');
SELECT is(atk.val(:'pc', format('SELECT public.mark_bill_printed_cloud(5000, %L)', :'since')) ->> 'marked', '0', 'B05 a "Try again" clears nothing more');

-- B06 "Print": any staff of the business (5002 has no permission at all), its own bill only, and only with a bills printer
SELECT atk.refused(atk.staff(901, 5003), r, 'NOT_FOUND', 'B06 ' || d)
  FROM (VALUES ('SELECT public.print_bill_again(999999)', 'a bill that does not exist'), ('SELECT public.print_bill_again(NULL)', 'no bill')) v(r, d);
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.print_bill_again(5000)', 'NO_PERMISSION', 'B06 a customer');
SELECT is(atk.run(atk.anon(), 'SELECT public.print_bill_again(5000)'), '42501', 'B06 anon');
SELECT atk.refused(atk.owner(902), 'SELECT public.print_bill_again(5000)', 'NO_BILL_PRINTER', 'B06 902 has no bills printer: its bill 5000 cannot print');
SELECT is((SELECT bill_print_at FROM public.reservation WHERE id_business = 902 AND id = 5000), NULL::timestamptz, 'B06 ... and 901''s printer never prints 902''s bill');
SELECT atk.allowed(atk.staff(901, 5002), 'SELECT public.print_bill_again(5000)', 'B06 any staff member prints the bill again, even with no permission');
SELECT ok((SELECT bill_print_at IS NOT NULL FROM public.reservation WHERE id_business = 901 AND id = 5000), 'B06 ... it waits');

-- B07 closed: the bill becomes the receipt; a receipt never waits on an open bill, nor a bill on a closed one
SELECT atk.allowed(atk.owner(901), 'SELECT public.close_bill(gen_random_uuid(), 5000, ''payment'', 1500, 5000, ''cash'')', 'B07 table 5 pays and closes');
SELECT is((SELECT bill_print_at IS NULL AND receipt_print_at IS NOT NULL FROM public.reservation WHERE id_business = 901 AND id = 5000), true, 'B07 the receipt waits');
SELECT throws_ok('UPDATE public.reservation SET bill_print_at = now() WHERE id_business = 901 AND id = 5000', '23514', NULL, 'B07 a bill waiting on a closed bill');
SELECT is(atk.val(atk.staff(901, 5003), 'SELECT public.print_bill_again(5000)') ->> 'kind', 'receipt', 'B07 Print on a closed bill is the receipt');

-- B08 the bills printer stops: nothing waits, and the PC reads nothing
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar', 58, false)$$, 'B08 no printer prints bills');
SELECT is((SELECT count(*) FROM public.reservation WHERE id_business = 901 AND (bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL)), 0::bigint,
  'B08 nothing waits');
SELECT is(atk.val(:'pc', 'SELECT public.list_bill_prints_cloud()'), '{"printer": null, "bills": []}'::jsonb, 'B08 nothing to print');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.print_bill_again(5000)', 'NO_BILL_PRINTER', 'B08 Print says to choose a bills printer');

SELECT * FROM finish();
ROLLBACK;

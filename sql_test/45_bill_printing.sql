-- sql_test/45_bill_printing.sql — BILL PRINT RULE (0241), as Riva's owner: one printer prints bills; asking for the bill
-- makes it wait for that printer, closing the bill makes the receipt wait, the shop PC prints and clears it
-- (compare-and-set), "Print" prints again, and nothing waits while no printer prints bills.
-- Reads of the waits run as the test's own role (logins cannot read them); the staff calls run as the login.
SELECT id AS owner FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
-- no bills printer yet: asking and closing leave nothing waiting, and "Print" says to choose one
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS b0 \gset
SELECT public.send_order(gen_random_uuid(), :b0, '[{"id_product":1001,"quantity":1}]');
SELECT public.set_bill_request(:b0, true);
SELECT test.expect_error($$SELECT public.print_bill_again($$ || :b0 || $$)$$, 'NO_BILL_PRINTER');
RESET ROLE;
SELECT test.eq((SELECT bill_print_at FROM public.reservation WHERE id_business = 1 AND id = :b0), NULL::timestamptz, 'no bills printer: the bill does not wait');
SELECT test.eq(public.fn_bill_prints(1), '{"printer": null, "bills": []}'::jsonb, 'no bills printer: nothing to print');

-- the counter printer prints bills
SET ROLE authenticated;
SELECT (public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true) ->> 'id')::bigint AS counter \gset
SELECT test.eq((SELECT (r ->> 'prints_bills')::boolean FROM jsonb_array_elements(public.list_printers('name', false, 0) -> 'rows') r
  WHERE (r ->> 'id')::bigint = :counter), true, 'list_printers says which printer prints bills');
SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80);
SELECT test.eq((SELECT (r ->> 'prints_bills')::boolean FROM jsonb_array_elements(public.list_printers('name', false, 0) -> 'rows') r
  WHERE (r ->> 'id')::bigint = :counter), true, 'saved again with no answer for bills (a version one back): it still prints them');
-- the table asks for the bill: 2 burgers, sent in two rounds
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS b1 \gset
SELECT public.send_order(gen_random_uuid(), :b1, '[{"id_product":1001,"quantity":1}]');
SELECT public.send_order(gen_random_uuid(), :b1, '[{"id_product":1001,"quantity":1}]');
SELECT public.set_bill_request(:b1, true);
RESET ROLE;
SELECT public.fn_bill_prints(1) AS bp \gset
SELECT test.eq(:'bp'::jsonb -> 'printer' ->> 'hardware_id', 'net:00:11:62:aa:bb:03', 'the bills printer is named with what it prints');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'bp'::jsonb -> 'bills') x WHERE (x ->> 'id_reservation')::bigint = :b1), 1::bigint,
  'asking for the bill makes it wait');
SELECT (SELECT x FROM jsonb_array_elements(:'bp'::jsonb -> 'bills') x WHERE (x ->> 'id_reservation')::bigint = :b1) AS p1 \gset
SELECT test.eq(:'p1'::jsonb ->> 'kind', 'bill', 'an open bill prints as a bill');
SELECT test.eq((SELECT (l ->> 'quantity')::numeric FROM jsonb_array_elements(:'p1'::jsonb -> 'lines') l WHERE l ->> 'price' =
  (SELECT price_sell::text FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :b1 AND id_product = 1001 LIMIT 1)
  AND l -> 'product' = (SELECT name FROM public.product WHERE id_business = 1 AND id = 1001)), 2::numeric, 'the same dish sent twice is one line of 2');
SELECT test.eq((SELECT sum((l ->> 'amount')::numeric)::numeric FROM jsonb_array_elements(:'p1'::jsonb -> 'lines') l), (:'p1'::jsonb ->> 'total')::numeric,
  'the lines add up to the total');
SELECT test.eq(:'p1'::jsonb -> 'currency' ->> 'code', (SELECT code::text FROM public.currency WHERE id_business = 1 AND is_base), 'in the base currency');
SELECT test.eq(:'p1'::jsonb ->> 'business', (SELECT name::text FROM public.business WHERE id = 1), 'with the business name');
-- printed: cleared; a second clear (a retry) changes nothing; a wrong time clears nothing
SELECT test.eq(public.mark_bill_printed(1, :b1, (:'p1'::jsonb ->> 'since')::timestamptz - interval '1 second') ->> 'marked', '0',
  'a wait from another time is not cleared');
SELECT test.eq(public.mark_bill_printed(2, :b1, (:'p1'::jsonb ->> 'since')::timestamptz) ->> 'marked', '0', 'another business clears nothing');
SELECT test.eq(public.mark_bill_printed(1, :b1, (:'p1'::jsonb ->> 'since')::timestamptz) ->> 'marked', '1', 'printed: cleared');
SELECT test.eq(public.mark_bill_printed(1, :b1, (:'p1'::jsonb ->> 'since')::timestamptz) ->> 'marked', '0', 'cleared twice: nothing more');
-- "Print": the bill again; tapped twice while waiting it still prints once; the Log says who
SET ROLE authenticated;
SELECT test.eq(public.print_bill_again(:b1) ->> 'kind', 'bill', 'Print on an open bill prints the bill');
RESET ROLE;
SELECT bill_print_at AS again FROM public.reservation WHERE id_business = 1 AND id = :b1 \gset
SET ROLE authenticated;
SELECT public.print_bill_again(:b1);
RESET ROLE;
SELECT test.eq((SELECT bill_print_at FROM public.reservation WHERE id_business = 1 AND id = :b1), :'again'::timestamptz, 'Print twice while it waits: one paper');
SELECT test.eq((SELECT count(*) FROM public.log WHERE id_business = 1 AND table_name = 'reservation' AND record_id = :b1 AND details ->> 'print_again' = 'bill'
  AND id_staff = :owner), 2::bigint, 'each Print leaves a Log row with who printed');
-- closed: the bill no longer waits, the receipt does, with how it was paid
SET ROLE authenticated;
SELECT public.close_bill(gen_random_uuid(), :b1, 'payment', (SELECT final_total FROM public.reservation WHERE id_business = 1 AND id = :b1), 1000, 'cash');
RESET ROLE;
SELECT test.eq((SELECT bill_print_at IS NULL AND receipt_print_at IS NOT NULL FROM public.reservation WHERE id_business = 1 AND id = :b1), true,
  'closing turns the bill into the receipt');
SELECT (SELECT x FROM jsonb_array_elements(public.fn_bill_prints(1) -> 'bills') x WHERE (x ->> 'id_reservation')::bigint = :b1) AS p2 \gset
SELECT test.eq(:'p2'::jsonb ->> 'kind', 'receipt', 'a closed bill prints as a receipt');
SELECT test.eq((SELECT m ->> 'method' FROM jsonb_array_elements(:'p2'::jsonb -> 'money') m WHERE m ->> 'type' = 'payment'), 'cash', 'with how it was paid');
SELECT test.eq((:'p2'::jsonb ->> 'closed_at') IS NOT NULL, true, 'with when it closed');
SELECT public.mark_bill_printed(1, :b1, (:'p2'::jsonb ->> 'since')::timestamptz);
SET ROLE authenticated;
SELECT test.eq(public.print_bill_again(:b1) ->> 'kind', 'receipt', 'Print on a closed bill prints the receipt');
RESET ROLE;
SELECT test.eq((SELECT receipt_print_at IS NOT NULL FROM public.reservation WHERE id_business = 1 AND id = :b1), true, 'the receipt waits again');

-- a debt shows its customer's name, never their phone; a cancelled payment and its cancel add up to nothing
SET ROLE authenticated;
SELECT (public.find_or_create_business_customer('Karim', '0771') ->> 'id')::bigint AS karim \gset
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS b2 \gset
SELECT public.send_order(gen_random_uuid(), :b2, '[{"id_product":1001,"quantity":1}]');
SELECT (public.record_payment(gen_random_uuid(), :b2, 1000, 1000, 'card') ->> 'payment')::numeric AS pay \gset
SELECT public.cancel_transaction(:pay, 'wrong bill');
SELECT public.close_bill(gen_random_uuid(), :b2, 'debt', p_id_business_customer => :karim);
RESET ROLE;
SELECT (SELECT x FROM jsonb_array_elements(public.fn_bill_prints(1) -> 'bills') x WHERE (x ->> 'id_reservation')::bigint = :b2) AS p3 \gset
SELECT test.eq((SELECT m ->> 'customer' FROM jsonb_array_elements(:'p3'::jsonb -> 'money') m WHERE m ->> 'type' = 'debt'), 'Karim', 'the debt names who owes it');
SELECT test.eq(position('0771' IN :'p3'), 0, 'never their phone');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'p3'::jsonb -> 'money') m WHERE m ->> 'type' = 'payment'), 0::bigint,
  'a cancelled payment is not on the receipt');

-- nobody waits any more: the waiter clears the request before it printed
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS b3 \gset
SELECT public.send_order(gen_random_uuid(), :b3, '[{"id_product":1001,"quantity":1}]');
SELECT public.set_bill_request(:b3, true);
SELECT public.set_bill_request(:b3, false);
RESET ROLE;
SELECT test.eq((SELECT bill_print_at FROM public.reservation WHERE id_business = 1 AND id = :b3), NULL::timestamptz, 'a request cleared before it printed: nothing prints');
-- an empty bill asked for prints nothing
SET ROLE authenticated;
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS b4 \gset
SELECT public.set_bill_request(:b4, true);
RESET ROLE;
SELECT test.eq((SELECT bill_print_at FROM public.reservation WHERE id_business = 1 AND id = :b4), NULL::timestamptz, 'an empty bill prints nothing');
SET ROLE authenticated;
SELECT public.set_bill_request(:b4, false);

-- late: on every staff screen after a minute
SELECT public.set_bill_request(:b3, true);
RESET ROLE;
UPDATE public.reservation SET bill_print_at = now() - interval '2 minutes' WHERE id_business = 1 AND id = :b3;
SET ROLE authenticated;
SELECT test.eq((SELECT x ->> 'what' FROM jsonb_array_elements(public.list_print_problems() -> 'bills') x WHERE (x ->> 'id_reservation')::bigint = :b3),
  'bill', 'a bill not printed after a minute is a printer problem');

-- the job moves to another printer: what waits stays, the old one stops (one bills printer)
SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar 2', 58, true);
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM public.printer WHERE id_business = 1 AND prints_bills), 1::bigint, 'one bills printer');
SELECT test.eq((SELECT hardware_id::text FROM public.printer WHERE id_business = 1 AND prints_bills), 'net:00:11:62:aa:bb:04', 'the new one prints bills');
SELECT test.eq((SELECT bill_print_at IS NOT NULL FROM public.reservation WHERE id_business = 1 AND id = :b3), true, 'what waited still waits');
-- stopped: nothing waits any more, so a printer chosen next month never prints this month's bills
SET ROLE authenticated;
SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar 2', 58, false);
RESET ROLE;
SELECT test.eq((SELECT count(*) FROM public.reservation WHERE id_business = 1 AND (bill_print_at IS NOT NULL OR receipt_print_at IS NOT NULL)), 0::bigint,
  'no bills printer left: nothing waits');
-- forgotten while it prints bills: the same
SET ROLE authenticated;
SELECT public.set_printer('net:00:11:62:aa:bb:04', 'Bar 2', 58, true);
SELECT public.print_bill_again(:b3);
SELECT public.remove_printer(id) FROM (SELECT (r ->> 'id')::bigint id FROM jsonb_array_elements(public.list_printers('name', false, 0) -> 'rows') r
  WHERE r ->> 'name' = 'Bar 2') x;
RESET ROLE;
SELECT test.eq((SELECT bill_print_at FROM public.reservation WHERE id_business = 1 AND id = :b3), NULL::timestamptz, 'the bills printer forgotten: nothing waits');

-- PRINTED BY 7 AM: a wait from before this morning's 7:00 is dropped, a fresh one kept
SET ROLE authenticated;
SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, true);
SELECT public.print_bill_again(:b3);
SELECT public.print_bill_again(:b2);
RESET ROLE;
UPDATE public.reservation SET receipt_print_at = now() - interval '2 days' WHERE id_business = 1 AND id = :b2;
SELECT public.fn_mark_closed_bills_printed(1);
SELECT test.eq((SELECT receipt_print_at FROM public.reservation WHERE id_business = 1 AND id = :b2), NULL::timestamptz, 'a receipt waiting since before 7:00 is dropped');
SELECT test.eq((SELECT bill_print_at IS NOT NULL FROM public.reservation WHERE id_business = 1 AND id = :b3), true, 'a bill asked for now still prints');
-- leave business 1 as it was: no bills printer, nothing waiting
SET ROLE authenticated;
SELECT public.set_printer('net:00:11:62:aa:bb:03', 'Counter', 80, false);
SELECT public.set_bill_request(:b3, false);
RESET ROLE;

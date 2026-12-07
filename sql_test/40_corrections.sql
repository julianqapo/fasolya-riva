-- sql_test/40_corrections.sql — corrections and the other money flows, as Riva's owner:
-- a bill closed on debt, partly paid back, then an item returned and a refund for a complaint (MONEY BACK
-- takes it off the debt before any cash leaves); a cash payment that was really card; an expense and its
-- cancel; tips; a booking deposit.
SELECT id AS owner FROM public.staff WHERE id_business = 1 AND is_admin \gset
SELECT test.login(1, :owner);
SET ROLE authenticated;
SELECT (public.find_or_create_business_customer('Ahmed', '0770') ->> 'id')::bigint AS ahmed \gset
SELECT test.eq((public.find_or_create_business_customer('Ahmed again', '0770') ->> 'id')::bigint, :ahmed::bigint, 'same phone finds the same customer');
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS ba \gset
SELECT public.send_order(gen_random_uuid(), :ba, '[{"id_product":1000,"quantity":3}]') -> 'id_reservation_order' ->> 0 AS la \gset
SELECT public.close_bill(gen_random_uuid(), :ba, 'debt', p_id_business_customer => :ahmed);
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :ahmed), 4500::bigint, 'Ahmed owes the 3 colas');
SELECT public.record_debt_payment(gen_random_uuid(), :ahmed, :ba, 2000, 1000, 'cash');
SELECT test.expect_error($$SELECT public.record_debt_payment(gen_random_uuid(), $$ || :ahmed || $$, $$ || :ba || $$, 9000, 1000, 'cash')$$, 'DEBT_OVERPAY');
SELECT test.expect_error($$SELECT public.return_items(gen_random_uuid(), $$ || :ba || $$, '[{"id_reservation_order": $$ || :la || $$, "quantity": 1}]', true, 'cash', NULL)$$, 'NOTE_REQUIRED');
-- one cola comes back: 1,500 comes off what Ahmed still owes on this bill, no cash leaves
SELECT public.return_items(gen_random_uuid(), :ba, ('[{"id_reservation_order": ' || :la || ', "quantity": 1}]')::jsonb, true, 'cash', 'returned unopened');
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :ahmed), 1000::bigint, 'debt 2,500 − 1,500');
SELECT test.eq((SELECT final_total FROM public.reservation WHERE id_business = 1 AND id = :ba), 3000::bigint, 'bill now 2 colas');
SELECT test.eq((SELECT paid FROM public.reservation WHERE id_business = 1 AND id = :ba), 3000::bigint, 'closed bill still balanced');
SELECT test.expect_error($$SELECT public.update_business_customer($$ || :ahmed || $$, 'Ahmed', '0770', NULL, true, true)$$, 'CUSTOMER_HAS_DEBT');
-- a complaint: 1,000 back; again off the debt first
SELECT public.refund_bill(gen_random_uuid(), :ba, 1000, 'cash', 'complaint');
SELECT test.eq((SELECT debt FROM public.business_customer WHERE id_business = 1 AND id = :ahmed), 0::bigint, 'debt cleared, no cash out');
SELECT test.eq((SELECT final_total = paid FROM public.reservation WHERE id_business = 1 AND id = :ba), true, 'still balanced after the refund');

-- a 15,000 burger paid "cash" that was really card: the IQD drawer goes down, the bill stays balanced
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bb \gset
SELECT public.send_order(gen_random_uuid(), :bb, '[{"id_product":1001,"quantity":1}]');
SELECT (public.record_payment(gen_random_uuid(), :bb, 15000, 1000, 'cash') ->> 'payment')::numeric AS pay \gset
SELECT public.close_bill(gen_random_uuid(), :bb);
SELECT balance AS drawer_before FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000 \gset
SELECT public.correct_transaction(gen_random_uuid(), :pay, 'card', NULL, NULL, NULL, NULL, 'was card');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000), (:drawer_before - 15000)::bigint, 'drawer lost the 15,000 that was never cash');
SELECT test.eq((SELECT final_total = paid FROM public.reservation WHERE id_business = 1 AND id = :bb), true, 'bill balanced after the correction');
SELECT test.expect_error($$SELECT public.correct_transaction(gen_random_uuid(), $$ || :pay || $$, 'transfer', NULL, NULL, NULL, NULL, 'again')$$, 'ALREADY_CANCELLED');

-- an expense and its cancel; tips can never be handed out beyond what was collected
SELECT (public.create_expenditure_type(gen_random_uuid(), 'Cleaning') ->> 'id')::bigint AS et \gset
SELECT (public.record_expenditure(gen_random_uuid(), :et, 5000, 1000, 'cash', NULL, 'Plumber') ->> 'id')::bigint AS ex \gset
SELECT public.cancel_expenditure(:ex);
SELECT test.expect_error($$SELECT public.cancel_expenditure($$ || :ex || $$)$$, 'ALREADY_CANCELLED');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000), (:drawer_before - 15000)::bigint, 'expense and its cancel even out');
SELECT test.expect_error($$SELECT public.record_add_take_money(gen_random_uuid(), -3000, 1000, true)$$, 'TIPS_EXCEEDED');
SELECT public.record_add_take_money(gen_random_uuid(), -2000, 1000, true);
SELECT test.eq((SELECT tips FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000), 450::bigint, 'tips 2,450 − 2,000 handed out');
-- list_expenses: the Expenses table, sorted, counted and paged by the database (TABLE READ RULE, 0133); 55 more, paid by transfer
SELECT count(public.record_expenditure(gen_random_uuid(), :et, 100 * i, 1000, 'transfer', NULL, 'Shop ' || lpad(i::text, 2, '0'))) FROM generate_series(1, 55) i;
SELECT public.list_expenses('date', true, 0) AS le \gset
SELECT test.eq((:'le'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.expenditure WHERE id_business = 1 AND id_reversed_transaction IS NULL),
  'list_expenses counts every expense, never a reversal row');
SELECT test.eq(jsonb_array_length(:'le'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 expenses');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_expenses('method', false, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_expenses('method', false, 50) -> 'rows')) t), (:'le'::jsonb ->> 'total')::numeric,
  'the two pages hold every expense once, even where the method ties');
SELECT test.eq((SELECT (r ->> 'amount')::numeric FROM jsonb_array_elements(public.list_expenses('amount', true, 0) -> 'rows') r LIMIT 1),
  (SELECT max(amount_in_base_currency) FROM public.expenditure WHERE id_business = 1 AND id_reversed_transaction IS NULL), 'sorted by amount, largest first');
SELECT test.eq((SELECT (r ->> 'cancelled')::boolean FROM jsonb_array_elements(public.list_expenses('amount', true, 0) -> 'rows') r WHERE (r ->> 'id')::bigint = :ex),
  true, 'the cancelled plumber stays, marked cancelled');
SELECT test.eq((:'le'::jsonb ->> 'month')::numeric, (SELECT sum(e.amount_in_base_currency) FROM public.expenditure e WHERE e.id_business = 1
  AND e.id_reversed_transaction IS NULL AND NOT EXISTS (SELECT 1 FROM public.expenditure r WHERE r.id_business = 1 AND r.id_reversed_transaction = e.id))::bigint,
  'this month leaves the cancelled expense out');
SELECT test.expect_error($$SELECT public.list_expenses('colour', false, 0)$$, 'INVALID_VALUE');
-- list_logs: the Change history table, sorted, counted and paged by the database (TABLE READ RULE, 0134); the 55 expenses above are 55 rows
SELECT public.list_logs('today', NULL, 'when', true, 0) AS lg \gset
SELECT test.eq((:'lg'::jsonb ->> 'total')::numeric, (SELECT count(*) FROM public.log WHERE id_business = 1 AND created_at >=
  (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1))) AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1)),
  'list_logs counts every change of today');
SELECT test.eq(jsonb_array_length(:'lg'::jsonb -> 'rows')::bigint, 50::bigint, 'a page holds 50 changes');
SELECT test.eq((SELECT count(DISTINCT r ->> 'id') FROM (SELECT jsonb_array_elements(public.list_logs('today', NULL, 'what', false, 0) -> 'rows') r
  UNION ALL SELECT jsonb_array_elements(public.list_logs('today', NULL, 'what', false, 50) -> 'rows')) t),
  least((:'lg'::jsonb ->> 'total')::numeric, 100), 'the two pages never share a change, even where the table ties');
SELECT test.eq((SELECT (r ->> 'id')::bigint FROM jsonb_array_elements(:'lg'::jsonb -> 'rows') r LIMIT 1),
  (SELECT max(id) FROM public.log WHERE id_business = 1), 'newest first');
SELECT test.eq((public.list_logs('30_days', :owner, 'who', false, 0) ->> 'total')::numeric,
  (SELECT count(*) FROM public.log WHERE id_business = 1 AND id_staff = :owner AND created_at >=
    (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1)) - interval '29 days') AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1)),
  'one person: only their changes');
SELECT test.expect_error($$SELECT public.list_logs('year', NULL, 'when', true, 0)$$, 'INVALID_VALUE');
-- list_currencies: the Settings currency table, sorted, counted and paged by the database (TABLE READ RULE, 0136)
SELECT test.eq((public.list_currencies('code', false, 0) ->> 'total')::numeric, (SELECT count(*) FROM public.currency WHERE id_business = 1), 'list_currencies counts every currency');
SELECT test.eq((SELECT bool_and((r ->> 'rate') IS NULL) FROM jsonb_array_elements(public.list_currencies('code', false, 0) -> 'rows') r WHERE (r ->> 'is_base')::boolean),
  true, 'the base has no rate');
SELECT test.eq((SELECT (r ->> 'rate')::numeric FROM jsonb_array_elements(public.list_currencies('code', false, 0) -> 'rows') r WHERE (r ->> 'id')::bigint = 1001),
  (SELECT rate FROM public.exchange_rate WHERE id_business = 1 AND id_currency_from = 1001), 'another currency carries its rate to the base');
SELECT test.eq((public.list_currencies('rate', true, 0) -> 'rows' -> -1 ->> 'is_base')::boolean, true, 'sorted by rate, the base (no rate) last');
SELECT test.expect_error($$SELECT public.list_currencies('colour', false, 0)$$, 'INVALID_VALUE');
-- list_printers: the Printers table, sorted, counted and paged by the database (TABLE READ RULE, 0137)
SELECT (public.create_menu(gen_random_uuid(), '{"en":"Bar","ar":"البار","syr":"-","ku":"-"}') ->> 'id')::bigint AS bar \gset
-- PRINTER RULE (0208): the printers the shop PC found are named, then given their sections
SELECT (public.set_printer('net:00:11:62:aa:bb:01', 'Kitchen printer', 80) ->> 'id')::bigint AS kitchen_printer \gset
SELECT (public.set_printer('net:00:11:62:aa:bb:02', ' Bar printer ', 58) ->> 'id')::bigint AS bar_printer \gset
SELECT public.set_menu_printer(1000, :kitchen_printer);
SELECT public.set_menu_printer(:bar, :kitchen_printer);
SELECT public.set_menu_printer(:bar, :bar_printer);
SELECT public.list_printers('sections', true, 0) AS lp \gset
SELECT test.eq((:'lp'::jsonb ->> 'total')::numeric, 2::bigint, 'list_printers counts every printer once');
SELECT test.eq(:'lp'::jsonb -> 'rows' -> 0 ->> 'name', 'Kitchen printer', 'sorted by how many sections it prints, most first');
SELECT test.eq(jsonb_array_length(:'lp'::jsonb -> 'rows' -> 0 -> 'sections')::bigint, 2::bigint, 'a printer carries the sections it prints');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'lp'::jsonb -> 'unprinted')),
  (SELECT count(*) FROM public.menu m WHERE m.id_business = 1 AND NOT m.is_deleted AND NOT EXISTS (SELECT 1 FROM public.menu_printer p WHERE p.id_business = 1 AND p.id_menu = m.id)),
  'the sections no printer prints');
SELECT test.eq((:'lp'::jsonb -> 'rows' -> 1) - 'sections' - 'id', '{"hardware_id":"net:00:11:62:aa:bb:02","name":"Bar printer","paper_mm":58,"prints_bills":false}'::jsonb, 'each printer with its own paper');
SELECT public.remove_menu_printer((SELECT id FROM public.menu_printer WHERE id_business = 1 AND id_printer = :bar_printer));
SELECT test.eq(public.list_printers('name', false, 0) -> 'rows' -> 0 -> 'sections', '[]'::jsonb, 'a printer with no section left keeps its name and is still listed');
SELECT public.remove_printer(:bar_printer);
SELECT test.eq((public.list_printers('name', false, 0) ->> 'total')::numeric, 1::bigint, 'a forgotten printer is gone');
SELECT test.expect_error($$SELECT public.list_printers('colour', false, 0)$$, 'INVALID_VALUE');

-- a booking with a 10,000 deposit: it cannot be cancelled while the deposit bill is open
SELECT (public.create_booking(gen_random_uuid(), NULL, now() + interval '2 days', 2, 'Sara', NULL) ->> 'id')::bigint AS bk \gset
SELECT (public.open_booking_bill(:bk) ->> 'id')::bigint AS bkb \gset
SELECT test.eq((public.open_booking_bill(:bk) ->> 'id')::bigint, :bkb::bigint, 'same deposit bill on a second tap');
SELECT public.record_payment(gen_random_uuid(), :bkb, 10000, 1000, 'cash');
SELECT test.expect_error($$SELECT public.cancel_booking($$ || :bk || $$, 'no_show')$$, 'BOOKING_BILL_OPEN');
SELECT public.mark_booking_arrived(:bk, NULL);
SELECT test.expect_error($$SELECT public.mark_booking_arrived($$ || :bk || $$, NULL)$$, 'BOOKING_NOT_PENDING');

-- RETURN DISCOUNT RULE: 2 burgers at 15,000 with 10,000 off, paid 20,000; 1 comes back → 10,000 back (before: 15,000)
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bd \gset
SELECT public.send_order(gen_random_uuid(), :bd, '[{"id_product":1001,"quantity":2}]') -> 'id_reservation_order' ->> 0 AS ld \gset
SELECT public.set_discount(:bd, NULL, 'amount', 10000);
SELECT public.close_bill(gen_random_uuid(), :bd, 'payment', 20000, 1000, 'cash');
SELECT test.eq((public.return_items(gen_random_uuid(), :bd, ('[{"id_reservation_order": ' || :ld || ', "quantity": 1}]')::jsonb, true, 'cash', 'returned')
                -> 'money_back' ->> 'refund')::numeric, 10000::numeric, 'a returned burger gives back what was paid for it, not its menu price');
SELECT test.eq((SELECT value FROM public.reservation_discount WHERE id_business = 1 AND id_reservation = :bd), 5000::bigint, 'the fixed discount halved with the bill');
SELECT test.eq((SELECT final_total = paid AND final_total = 10000 FROM public.reservation WHERE id_business = 1 AND id = :bd), true, 'the kept burger cost 10,000, balanced');
-- a complaint first: 30,000 paid, 20,000 back, then 1 of 2 burgers back → 5,000 back (before: 10,000, the kept burger free)
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bc \gset
SELECT public.send_order(gen_random_uuid(), :bc, '[{"id_product":1001,"quantity":2}]') -> 'id_reservation_order' ->> 0 AS lc \gset
SELECT public.close_bill(gen_random_uuid(), :bc, 'payment', 30000, 1000, 'cash');
SELECT public.refund_bill(gen_random_uuid(), :bc, 20000, 'cash', 'complaint');
SELECT test.eq((public.return_items(gen_random_uuid(), :bc, ('[{"id_reservation_order": ' || :lc || ', "quantity": 1}]')::jsonb, true, 'cash', 'returned')
                -> 'money_back' ->> 'refund')::numeric, 5000::numeric, 'after a complaint the kept burger still costs 5,000');
-- list_bookings (0138): the deposit booking above is in 'later' (in 2 days), with its deposit bill
SELECT test.eq((SELECT (r ->> 'deposit')::numeric FROM jsonb_array_elements(public.list_bookings('later', 'when', false, 0) -> 'rows') r WHERE (r ->> 'id')::bigint = :bk),
  10000::bigint, 'a booking carries what was paid on its deposit bill');
SELECT test.eq((public.list_bookings('later', 'when', false, 0) ->> 'total')::numeric,
  (SELECT count(*) FROM public.booking WHERE id_business = 1 AND booked_for >= (((now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1))::date + 2)::timestamp
     AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1))),
  'later counts every booking from the day after tomorrow');
SELECT test.expect_error($$SELECT public.list_bookings('yesterday', 'when', false, 0)$$, 'INVALID_VALUE');
-- list_closed_bills (0139): the closed bills of today, and one found by its number
SELECT test.eq((public.list_closed_bills('today', NULL, 'closed', true, 0) ->> 'total')::numeric,
  (SELECT count(*) FROM public.reservation WHERE id_business = 1 AND is_discharged AND COALESCE(discharged_at, updated_at) >=
    (date_trunc('day', now() AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1))) AT TIME ZONE (SELECT timezone FROM public.business WHERE id = 1)),
  'list_closed_bills counts the bills closed today');
SELECT test.eq((public.list_closed_bills('today', :bc, 'closed', true, 0) -> 'rows' -> 0 ->> 'id')::bigint, :bc::bigint, 'a bill number finds its bill');
SELECT test.eq((SELECT bool_and(a >= b) FROM (SELECT (r ->> 'final_total')::numeric a, lead((r ->> 'final_total')::numeric) OVER (ORDER BY o) b
  FROM jsonb_array_elements(public.list_closed_bills('30_days', NULL, 'total', true, 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL), true, 'sorted by total, largest first');
SELECT test.expect_error($$SELECT public.list_closed_bills('year', NULL, 'closed', true, 0)$$, 'INVALID_VALUE');
RESET ROLE;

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
SELECT (public.record_payment(gen_random_uuid(), :bb, 15000, 1000, 'cash') ->> 'payment')::bigint AS pay \gset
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
                -> 'money_back' ->> 'refund')::bigint, 10000::bigint, 'a returned burger gives back what was paid for it, not its menu price');
SELECT test.eq((SELECT value FROM public.reservation_discount WHERE id_business = 1 AND id_reservation = :bd), 5000::bigint, 'the fixed discount halved with the bill');
SELECT test.eq((SELECT final_total = paid AND final_total = 10000 FROM public.reservation WHERE id_business = 1 AND id = :bd), true, 'the kept burger cost 10,000, balanced');
-- a complaint first: 30,000 paid, 20,000 back, then 1 of 2 burgers back → 5,000 back (before: 10,000, the kept burger free)
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bc \gset
SELECT public.send_order(gen_random_uuid(), :bc, '[{"id_product":1001,"quantity":2}]') -> 'id_reservation_order' ->> 0 AS lc \gset
SELECT public.close_bill(gen_random_uuid(), :bc, 'payment', 30000, 1000, 'cash');
SELECT public.refund_bill(gen_random_uuid(), :bc, 20000, 'cash', 'complaint');
SELECT test.eq((public.return_items(gen_random_uuid(), :bc, ('[{"id_reservation_order": ' || :lc || ', "quantity": 1}]')::jsonb, true, 'cash', 'returned')
                -> 'money_back' ->> 'refund')::bigint, 5000::bigint, 'after a complaint the kept burger still costs 5,000');
RESET ROLE;

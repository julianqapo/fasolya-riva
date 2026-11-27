-- sql_test/10_bill_flow.sql — a table's dinner from opening to closing, as Riva's waiter, and the
-- attacks on it: a retry, another business's ids, a missing permission, a fake price, too little stock,
-- changes after closing.
SELECT test.login(1, 1000);
SET ROLE authenticated;

-- open table 5; a second waiter opening it lands on the same bill
SELECT (public.open_bill(gen_random_uuid(), 1000, 'on_site') ->> 'id_reservation')::bigint AS bill \gset
SELECT test.eq((public.open_bill(gen_random_uuid(), 1000, 'on_site') ->> 'id_reservation')::bigint, :bill::bigint, 'same open bill for table 5');

-- 9 colas: the batch expiring first (3 at 800) is sold first, the rest from the other batch (FEFO)
SELECT public.send_order('00000000-0000-0000-0000-000000000001', :bill, '[{"id_product":1000,"quantity":9}]') -> 'id_reservation_order' ->> 0 AS line \gset
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :bill), 2::bigint, 'line split over two batches');
RESET ROLE;   -- the waiter may not read costs (COST READ RULE); the test reads them directly
SELECT test.eq((SELECT price_buy FROM public.reservation_order WHERE id_business = 1 AND id = :line), 800::bigint, 'parent line from the batch expiring first');
SET ROLE authenticated;
-- "Try again" with the same key saves nothing twice; the same key with other values is refused
SELECT test.eq((public.send_order('00000000-0000-0000-0000-000000000001', :bill, '[{"id_product":1000,"quantity":9}]') -> 'id_reservation_order' ->> 0), :'line', 'retry returns the first result');
SELECT test.eq((SELECT count(*) FROM public.reservation_order WHERE id_business = 1 AND id_reservation = :bill), 2::bigint, 'retry added nothing');
SELECT test.expect_error($$SELECT public.send_order('00000000-0000-0000-0000-000000000001', $$ || :bill || $$, '[{"id_product":1000,"quantity":2}]')$$, 'REQUEST_KEY_REUSED');
-- a burger made in the kitchen: its cost comes from product_prep
SELECT public.send_order('00000000-0000-0000-0000-000000000002', :bill, '[{"id_product":1001,"quantity":1}]');
SELECT test.eq((SELECT total FROM public.reservation WHERE id_business = 1 AND id = :bill), 28500::bigint, 'bill total 9 x 1,500 + 15,000');
RESET ROLE;   -- COST READ RULE: read directly
SELECT test.eq((SELECT profit FROM public.reservation WHERE id_business = 1 AND id = :bill), 28500::bigint - 2400 - 4500 - 5000, 'profit counts each batch''s cost');
SET ROLE authenticated;
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000), 1.000, 'one cola left');

-- "Wants bill" and moving the bill (0125): the waiter marks table 5, the bill moves to table 6 and back, keeping the mark
SELECT test.eq(public.set_bill_request(:bill, true) ->> 'bill_requested_at' IS NOT NULL, true, 'table 5 wants the bill');
RESET ROLE;
INSERT INTO public.place (id, id_business, number) VALUES (1001, 1, 6);
SET ROLE authenticated;
SELECT test.eq((public.move_bill(:bill, 1001) ->> 'moved')::boolean, true, 'the bill moves to table 6');
SELECT test.eq((SELECT id_place FROM public.reservation WHERE id_business = 1 AND id = :bill), 1001::bigint, 'it sits at table 6');
SELECT test.eq((public.move_bill(:bill, 1001) ->> 'moved')::boolean, false, '"Try again": already there');
SELECT test.eq((public.move_bill(:bill, 1000) ->> 'moved')::boolean, true, 'and back to table 5');
SELECT test.eq((SELECT bill_requested_at IS NOT NULL FROM public.reservation WHERE id_business = 1 AND id = :bill), true, 'still wants the bill after the moves');

-- attacks
SELECT test.expect_error($$SELECT public.send_order(gen_random_uuid(), $$ || :bill || $$, '[{"id_product":1000,"quantity":5}]')$$, 'INSUFFICIENT_STOCK');
SELECT test.expect_error($$SELECT public.send_order(gen_random_uuid(), $$ || :bill || $$, '[{"id_product":1000,"quantity":1}]', 1)$$, '42883');  -- no price input exists
SELECT test.expect_error($$SELECT public.send_order(NULL, $$ || :bill || $$, '[{"id_product":1000,"quantity":1}]')$$, 'REQUEST_KEY_MISSING');
SELECT test.expect_error($$UPDATE public.reservation_order SET price_sell = 0$$, '42501');                -- no login may write a table
SELECT test.expect_error($$SELECT public.fn_place_order_line(1, 1000, 1, 1000, 1, NULL, NULL, NULL, NULL, NULL)$$, '42501');  -- internal

-- discount, then pay: $10 (13,100 IQD) now, the rest at closing with "keep the change"
SELECT public.set_discount(:bill, NULL, 'percent', 10);
SELECT test.eq((SELECT final_total FROM public.reservation WHERE id_business = 1 AND id = :bill), 25650::bigint, 'final total after 10%');
SELECT public.record_payment(gen_random_uuid(), :bill, 1000, 1001, 'cash');
SELECT test.eq((SELECT paid FROM public.reservation WHERE id_business = 1 AND id = :bill), 13100::bigint, '$10 counted as 13,100');
SELECT public.close_bill(gen_random_uuid(), :bill, 'payment', 15000, 1000, 'cash', p_keep_change => true);
SELECT test.eq((SELECT bill_requested_at IS NULL FROM public.reservation WHERE id_business = 1 AND id = :bill), true, 'paid and closed: "wants bill" ended by itself');
SELECT test.eq((SELECT is_discharged FROM public.reservation WHERE id_business = 1 AND id = :bill), true, 'bill closed');
RESET ROLE;   -- the waiter may not read the drawer (FINANCE READ RULE); the test reads it directly
SELECT test.eq((SELECT tips FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000), 2450::bigint, 'the rest of 15,000 is the tip');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = 1000), 15000::bigint, 'IQD drawer holds the 15,000 handed over');
SELECT test.eq((SELECT balance FROM public.business_summary WHERE id_business = 1 AND id_currency = 1001), 1000::bigint, 'USD drawer holds $10');
SELECT test.login(1, 1000);

-- after closing: nothing may be added, cancelled or paid
SELECT test.expect_error($$SELECT public.send_order(gen_random_uuid(), $$ || :bill || $$, '[{"id_product":1001,"quantity":1}]')$$, 'BILL_CLOSED');
SELECT test.expect_error($$SELECT public.cancel_order_line($$ || :line || $$, false)$$, 'BILL_CLOSED');
SELECT test.expect_error($$SELECT public.record_payment(gen_random_uuid(), $$ || :bill || $$, 100, 1000, 'cash')$$, 'BILL_CLOSED');
SELECT test.expect_error($$SELECT public.remove_discount($$ || :bill || $$, NULL)$$, 'BILL_CLOSED');

-- business isolation: Adam's waiter has the same staff id and sees the same bill number, but it is not his
RESET ROLE;
SELECT test.login(2, 1000);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.send_order(gen_random_uuid(), $$ || :bill || $$, '[{"id_product":1000,"quantity":1}]')$$, 'NOT_FOUND');
SELECT test.expect_error($$SELECT public.cancel_order_line($$ || :line || $$, false)$$, 'NOT_FOUND');
-- permission: Adam's waiter may not take payments
SELECT (public.open_bill(gen_random_uuid(), 1000, 'on_site') ->> 'id_reservation')::bigint AS bill2 \gset
SELECT test.expect_error($$SELECT public.record_payment(gen_random_uuid(), $$ || :bill2 || $$, 100, 1000, 'cash')$$, 'NO_PERMISSION');
-- a login with no staff claims is refused everywhere
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', false);
SET ROLE authenticated;
SELECT test.expect_error($$SELECT public.open_bill(gen_random_uuid(), 1000, 'on_site')$$, 'NO_PERMISSION');
RESET ROLE;
-- Riva's stock was never touched by Adam's actions
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 2 AND id = 1000), 10.000, 'Adam''s stock untouched');

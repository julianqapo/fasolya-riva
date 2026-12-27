-- sql_test/attack/144_cancelled_debt_hidden_customer.sql — DEBT CONFIRMATION RULE (0432, cloud):
-- when a mistaken debt on an app customer is reversed (moved to another customer via correct_transaction, or cancelled),
-- list_my_debts and list_my_visits no longer show it, answer_debt refuses answering it (NOT_FOUND), and start_debt_payment
-- refuses paying it (NOT_FOUND). Real debts (open, paid, or reduced by bill refund) remain visible as before.
-- Seed: customer c1 joined 901's bill 5000 (1,500 cola), c2 joined 901's bill 5001 (1,500 cola); walk-in customer 5000 Ahmed.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- Switch ZainCash on so start_debt_payment can be tested on confirmed debts
SELECT id AS owner901 FROM public.staff WHERE id_business = 901 AND is_admin \gset
SET LOCAL ROLE fasolya_payments;
SELECT public.save_payment_gateway(901, :owner901,
  'zaincash', '{"client_id":"758055f4a8044779"}'::jsonb, true, gen_random_uuid(), 'Pefp');
RESET ROLE;
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'CD setup: ZainCash on');

-- ── CD01: confirmed debt moved off app customer c1 to walk-in customer Ahmed via correct_transaction ───────────────────
SELECT id AS j1 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = 5000 AND NOT is_discharged \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j1)) ->> 'id')::bigint AS r1 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'CD01 setup: c1 confirms 1,500');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_debt_request => %s)$$, :r1),
  'CD01 setup: bill 5000 closes on c1');

SELECT (atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 ->> 'id')::bigint AS dc1 \gset
SELECT id AS debt_tx1 FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = 5000 AND type = 'debt' \gset
SELECT is((SELECT jsonb_array_length(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()'))), 1, 'CD01 setup: c1 sees 1 debt');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 -> 'my_debt', '1500.000'::jsonb,
  'CD01 setup: Visit History shows 1,500 debt');

-- Manager fixes the mistake: moves the 1,500 debt off c1 onto walk-in customer 5000 (reverses debt_tx1)
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, 5000, NULL, NULL, NULL, 'wrong customer')$$, :debt_tx1),
  'CD01: manager moves debt off c1 to Ahmed');

-- Fails before 0432: list_my_debts still returned the reversed 1,500 row, list_my_visits still summed my_debt = 1,500
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()'), '[]'::jsonb,
  'CD01: reversed/moved debt is gone from list_my_debts');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 -> 'my_debt', '0'::jsonb,
  'CD01: Visit History shows my_debt = 0 after debt moved off c1');
SELECT is(atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_visits(0)') -> 'visits' -> 0 -> 'my_owed', '0'::jsonb,
  'CD01: Visit History shows my_owed = 0');
SELECT is(jsonb_array_length(atk.val(atk.cust(atk.c(1)), $$SELECT public.list_my_visits(0, 'unpaid')$$) -> 'visits'), 0,
  'CD01: visit is no longer in unpaid filter');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.answer_debt(901, %s, true)', :dc1), 'NOT_FOUND',
  'CD01: answer_debt refuses reversed debt confirmation');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(gen_random_uuid(), 901, %s)', :dc1), 'NOT_FOUND',
  'CD01: start_debt_payment refuses reversed debt confirmation');

-- ── CD02: pending debt on app customer c2 reversed before c2 answers ───────────────────────────────────────────────────
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c2'))) ->> 'id') AS bc2 \gset
ALTER TABLE public.reservation_transaction DISABLE TRIGGER trg_reservation_transaction_debt_join;
INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, amount, amount_in_base_currency,
  id_business_customer, id_staff) VALUES (901, 5001, 5000, 1, 'debt', 1500, 1500, :bc2, 5003)
RETURNING id AS debt_tx2 \gset
ALTER TABLE public.reservation_transaction ENABLE TRIGGER trg_reservation_transaction_debt_join;
SELECT id AS dc2 FROM public.debt_confirmation WHERE id_business = 901 AND id_reservation_transaction = :debt_tx2 \gset
SELECT is((SELECT jsonb_array_length(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_debts()'))), 1,
  'CD02 setup: c2 sees 1 pending debt');

-- Staff cancels the mistaken debt row on open bill 5001
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'mistake', gen_random_uuid())$$, :debt_tx2),
  'CD02: manager cancels mistaken pending debt');
SELECT is(atk.val(atk.cust(atk.c(2)), 'SELECT public.list_my_debts()'), '[]'::jsonb,
  'CD02: cancelled pending debt disappears from list_my_debts');
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.answer_debt(901, %s, true)', :dc2), 'NOT_FOUND',
  'CD02: c2 cannot confirm a cancelled debt');
SELECT atk.refused(atk.cust(atk.c(2)), format('SELECT public.answer_debt(901, %s, false)', :dc2), 'NOT_FOUND',
  'CD02: c2 cannot deny a cancelled debt');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/65_money_is_a_number.sql — MONEY IS A NUMBER RULE and CENT STEP RULE (0244): money is saved as the number
-- people type, at most 3 digits after the point, in every currency; a currency has no decimal places. Attacks: an amount
-- with 4 digits after the point on every function that takes money (refused with AMOUNT_DECIMALS, nothing saved), the
-- "keep the change" split in another currency, and catalog guards so a new money input or column cannot go back to whole
-- smallest units. Fails before 0244: $10.25 could not be typed at all (amounts were whole cents, scaled by decimal places),
-- and 1.2345 was rounded quietly to 1.
-- Restaurant 901: base IQD 5000, USD 5001 at 1 USD = 1,310 IQD; dish 5001 (15,000), cola 5000 (1,500, batch 5000);
-- invoice 5000; business customer 5000 'Ahmed'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- MN01 a dollar amount with cents is saved as typed, and converted to the base once, rounded to 3 digits
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b1 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b1));
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd0 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 10.25, 5001, 'cash')$$, :b1),
  'MN01 allowed: $10.25 in cash');
SELECT is((SELECT trim_scale(amount) || '/' || trim_scale(amount_in_base_currency) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b1 AND type = 'payment'), '10.25/13427.5',
  'MN01 the payment is $10.25, worth 13,427.5 IQD at 1,310 (fails before 0244: whole cents only)');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) - :usd0, 10.25::numeric,
  'MN01 the dollar drawer holds $10.25 more');

-- MN02 CENT STEP RULE: "keep the change" in dollars pays what is left to the cent; the rest is the tip, and the bill is exact
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 5, 5001, 'cash', p_keep_change => true)$$, :b1),
  'MN02 allowed: $5 for the 1,572.5 IQD left, keep the change');
SELECT is((SELECT string_agg(type || ':' || trim_scale(amount), ' ' ORDER BY id) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :b1), 'payment:10.25 payment:1.21 tip:3.79',
  'MN02 $1.21 pays the 1,572.5 left ($1.20 is 1,572, short by 0.5), $3.79 is the tip');
SELECT is((SELECT trim_scale(paid) || '/' || is_discharged FROM public.reservation WHERE id_business = 901 AND id = :b1), '15000/true',
  'MN02 the bill is paid exactly, 15,000, and closed (the 1,585.1 the $1.21 is worth is capped at what was left)');

-- MN03 more than 3 digits after the point is refused on every function that takes money, and nothing is saved
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b2 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b2));
SELECT (atk.val(atk.owner(901), 'SELECT public.create_expenditure_type(gen_random_uuid(), ''rent'')') ->> 'id')::bigint AS rent \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1.2345, 5001, 'cash')$$, :b2),
  'AMOUNT_DECIMALS', 'MN03 a payment of $1.2345 (saved as $1 before 0244)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 0.0005, 5001)$$, :b2),
  'AMOUNT_DECIMALS', 'MN03 change of $0.0005');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 0, NULL, 0.0001)$$, :b2),
  'AMOUNT_DECIMALS', 'MN03 a tip of $0.0001');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000.0001, 5000, 'cash')$$, :b2),
  'AMOUNT_DECIMALS', 'MN03 a closing payment of 15,000.0001');
SELECT atk.refused(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 1.2345, 5001)', 'AMOUNT_DECIMALS',
  'MN03 cash in of $1.2345');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 1.2345, 5001, 'cash', NULL, 'x')$$, :rent),
  'AMOUNT_DECIMALS', 'MN03 an expense of $1.2345');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_invoice_payment(gen_random_uuid(), 5000, 'payment', 1.2345, 5001, 'cash')$$,
  'AMOUNT_DECIMALS', 'MN03 a supplier payment of $1.2345');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_product_price(5000, 1500.0001)', 'AMOUNT_DECIMALS', 'MN03 a price of 1,500.0001');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_product_prep_cost(5001, 5000.0001)', 'AMOUNT_DECIMALS', 'MN03 a kitchen cost of 5,000.0001');
SELECT atk.refused(atk.owner(901), format($$SELECT public.set_discount(%s, NULL, 'amount', 0.0001)$$, :b2), 'AMOUNT_DECIMALS',
  'MN03 a discount of 0.0001');
SELECT atk.refused(atk.owner(901), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 10.0001, 'purchase', 5000)$$, 'AMOUNT_DECIMALS',
  'MN03 stock received for a total of 10.0001');
SELECT atk.refused(atk.owner(901), $$SELECT public.correct_batch(5000, 7, 5250.0001, 'x')$$, 'AMOUNT_DECIMALS', 'MN03 a batch corrected to 5,250.0001');
SELECT atk.refused(atk.owner(901), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 0.0001, 'cash', 'x')$$, :b1), 'AMOUNT_DECIMALS',
  'MN03 a refund of 0.0001');
SELECT atk.refused(atk.owner(901), format($$SELECT public.write_off_debt(gen_random_uuid(), 5000, %s, 0.0001, 'x')$$, :b1), 'AMOUNT_DECIMALS',
  'MN03 a debt written off by 0.0001');
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 0.0001, 5000, 'cash')$$, :b1),
  'AMOUNT_DECIMALS', 'MN03 a debt paid by 0.0001');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 10.2501, NULL, 'x')$$,
    (SELECT min(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :b1 AND type = 'payment')),
  'AMOUNT_DECIMALS', 'MN03 a payment corrected to $10.2501');

-- MN04 allowed: 3 digits after the point (the Kuwaiti dinar's fils), in any currency
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) AS usd1 \gset
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 1.255, 5001)', 'MN04 allowed: cash in of 1.255');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001) - :usd1, 1.255::numeric,
  'MN04 the drawer holds 1.255 more, not rounded');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_product_price(5000, 1500.5)', 'MN04 allowed: a price of 1,500.5');
SELECT is((SELECT trim_scale(price) FROM public.product_price WHERE id_business = 901 AND id_product = 5000)::text, '1500.5', 'MN04 ... saved as typed');

-- MN05 the table never holds more than 3 digits after the point, whatever writes it
SELECT throws_ok($$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency)
    VALUES (901, 5000, 1, NULL, 20000000000000000, 0)$$, '22003', NULL, 'MN05 an amount past the column straight into the table');
SELECT is((SELECT pg_catalog.format_type(a.atttypid, a.atttypmod) FROM pg_attribute a
            WHERE a.attrelid = 'public.reservation_transaction'::regclass AND a.attname = 'amount'), 'numeric(19,3)',
  'MN05 a payment row holds a number with 3 digits after the point');

-- MN06 guards over the whole catalog, so a new table, column or function cannot bring the smallest unit back
SELECT is((SELECT coalesce(string_agg(c.relname || '.' || a.attname, ', ' ORDER BY 1), '') FROM pg_attribute a
             JOIN pg_class c ON c.oid = a.attrelid AND c.relkind = 'r' AND c.relnamespace = 'public'::regnamespace
            WHERE a.attnum > 0 AND NOT a.attisdropped AND a.atttypid = 'bigint'::regtype
              AND a.attname ~ '^(amount|price|cost|total|final_total|paid|profit|final_profit|balance|tips|debt|customer_debt|value|due|total_due|fee)(_|$)'
              AND (c.relname, a.attname) NOT IN (('subscription_plan', 'fee'), ('business_subscription', 'fee'))), '',
  'MN06 guard: no money column is a whole number (only the subscription fee, Stripe''s cents, is)');
SELECT is((SELECT coalesce(string_agg(DISTINCT p.oid::regprocedure::text, ', '), '') FROM pg_proc p,
             unnest(p.proargnames, p.proargtypes::oid[]) WITH ORDINALITY AS x(n, t, i)
            WHERE p.pronamespace = 'public'::regnamespace AND t = 'bigint'::regtype
              AND n IN ('p_amount', 'p_price', 'p_cost', 'p_total_cost', 'p_total', 'p_value', 'p_tip_amount', 'p_change_amount',
                        'p_pay_for', 'p_write_off_amount', 'p_debt_amount', 'p_amount_base')
              AND p.proname <> 'record_subscription_payment'), '',
  'MN06 guard: no function takes money as a whole number (only the subscription payment, in Stripe''s cents)');
SELECT is((SELECT coalesce(string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prosrc ~ 'decimal_places'), '',
  'MN06 guard: no function reads a currency''s decimal places');
SELECT is((SELECT count(*) FROM pg_attribute WHERE attrelid = 'public.currency'::regclass AND attname = 'decimal_places' AND NOT attisdropped),
  0::bigint, 'MN06 a currency has no decimal places');
SELECT is((SELECT coalesce(string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND (has_function_privilege('authenticated', p.oid, 'EXECUTE') OR has_function_privilege('fasolya_local_server', p.oid, 'EXECUTE'))
              AND p.proargnames && ARRAY['p_amount', 'p_price', 'p_cost', 'p_total_cost', 'p_value', 'p_tip_amount', 'p_change_amount', 'p_pay_for',
                                         'p_write_off_amount', 'p_debt_amount']
              AND p.prosrc !~ 'fn_check_amount' AND p.prosrc !~ 'fn_take_payment\(' AND p.prosrc !~ 'fn_ask_debt\('
              AND p.proname <> 'record_subscription_payment'), '',
  'MN06 guard: every function a login calls with money checks it (fn_check_amount), itself or through the one payment logic');
SELECT is(atk.drift(), '', 'MN06 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

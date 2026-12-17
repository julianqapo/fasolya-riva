-- sql_test/attack/31_number_limits.sql — category F08 (0144, 0145, NUMBER LIMIT RULE): a quantity has at most 3 decimals and
-- is below 100,000,000,000; a money amount, typed or worked out, is at most 10^15 in its smallest unit. Each is refused with
-- its own code (QUANTITY_DECIMALS, NUMBER_TOO_BIG) and nothing is saved. Before 0144 these numbers got a bare database
-- error ("Something went wrong") or were rounded quietly: 0.0004 became 0.000 and failed a CHECK, 1.0006 was sold as 1.001.
-- Restaurant 901: open bill 5000, cola 5000 (stock, batch 5000), dish 5001 (made in the kitchen), invoice 5000.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;

-- quantities
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":0.0004}]')$$,
  'QUANTITY_DECIMALS', 'F08 a sale of 0.0004 (rounded to 0 before 0144): refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1.0006}]')$$,
  'QUANTITY_DECIMALS', 'F08 a sale of 1.0006 (sold as 1.001 before 0144): refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":100000000000}]')$$,
  'NUMBER_TOO_BIG', 'F08 a quantity past the column: refused');
-- sold and stocked by the kilo: a piece is whole numbers only (UNIT RULE, 112)
SELECT (atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Grill","ar":"-","syr":"-","ku":"-"}', 'kg')$$) ->> 'id')::bigint AS grill \gset
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_price(%s, 10000)', :grill), 'F08 setup: a grill by the kilo');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_product_prep_cost(%s, 5000)', :grill), 'F08 setup: its kitchen cost');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":%s,"quantity":1.255}]')$$, :grill),
  'F08 allowed: a quantity with 3 decimals');
SELECT atk.refused(atk.owner(901), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 0.0004, 10, 'purchase', 5000, NULL)$$,
  'QUANTITY_DECIMALS', 'F08 stock received with 4 decimals: refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.correct_batch(5000, 7.0005, 5250)$$, 'QUANTITY_DECIMALS', 'F08 a batch corrected with 4 decimals: refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_damage(gen_random_uuid(), 5000, 0.0004, 'x')$$, 'QUANTITY_DECIMALS',
  'F08 damage with 4 decimals: refused');
SELECT atk.refused(atk.owner(901), format('SELECT public.return_items(gen_random_uuid(), 5000, %L, true, ''cash'', ''x'')',
    jsonb_build_array(jsonb_build_object('id_reservation_order',
      (SELECT min(id) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL AND NOT is_deleted),
      'quantity', 0.0004))::text),
  'QUANTITY_DECIMALS', 'F08 a return of 0.0004: refused');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":0.0004}]', 'on_site', NULL, NULL)$$,
  'QUANTITY_DECIMALS', 'F08 an app checkout of 0.0004 (refused with no code before 0145): refused');

-- money amounts, typed
SELECT atk.refused(atk.owner(901), 'SELECT public.record_payment(gen_random_uuid(), 5000, 1000000000000001, 5000, ''cash'')', 'NUMBER_TOO_BIG',
  'F08 a payment above 10^15: refused');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_payment(gen_random_uuid(), 5000, 1000000000000000, 5000, ''card'')',
  'F08 allowed: a payment of exactly 10^15');
SELECT atk.refused(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 9000000000000000000, 5000)', 'NUMBER_TOO_BIG',
  'F08 cash in of 19 digits (saved before 0144, overflowing the next total): refused');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_product_price(5001, 10000000000000000)', 'NUMBER_TOO_BIG', 'F08 a price above 10^15: refused');
SELECT atk.refused(atk.owner(901), 'SELECT public.set_product_prep_cost(5001, 10000000000000000)', 'NUMBER_TOO_BIG', 'F08 a kitchen cost above 10^15: refused');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_discount(5000, NULL, 'amount', 10000000000000000)$$, 'NUMBER_TOO_BIG', 'F08 a discount above 10^15: refused');
SELECT atk.refused(atk.owner(901), 'SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 10000000000000000, ''purchase'', 5000, NULL)',
  'NUMBER_TOO_BIG', 'F08 a batch total above 10^15: refused');
SELECT atk.refused(atk.owner(901), 'SELECT public.record_invoice_payment(gen_random_uuid(), 5000, ''payment'', 10000000000000000, 5000, ''card'')',
  'NUMBER_TOO_BIG', 'F08 a supplier payment above 10^15: refused');
SELECT atk.refused(atk.owner(901), format('SELECT public.record_expenditure(gen_random_uuid(), %s, 10000000000000000, 5000, ''cash'', NULL, ''x'')',
    (atk.val(atk.owner(901), 'SELECT public.create_expenditure_type(gen_random_uuid(), ''rent'')') ->> 'id')),
  'NUMBER_TOO_BIG', 'F08 an expense above 10^15: refused');

-- money amounts, worked out
SELECT atk.bought(atk.owner(901), 5000, '{"en":"Saffron","ar":"-","syr":"-","ku":"-"}', 'kg') AS saffron \gset
SELECT atk.refused(atk.owner(901), format('SELECT public.receive_stock(gen_random_uuid(), %s, 0.001, 1000000000000000, ''purchase'', 5000, NULL)', :saffron),
  'NUMBER_TOO_BIG', 'F08 a batch whose cost of one is above 10^15 (a huge total over a tiny quantity): refused');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_product_price(5001, 1000000000000000)', 'F08 setup: a price of exactly 10^15');
SELECT atk.refused(atk.owner(901), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5001,"quantity":2}]')$$,
  'NUMBER_TOO_BIG', 'F08 a line worth 2 x 10^15: refused');

-- the table itself refuses an amount past the limit, whatever writes it (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct($$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount, amount_in_base_currency)
    VALUES (901, 5000, 1, NULL, 2000000000000000, 0)$$), 'NUMBER_TOO_BIG', 'F08 a cash row above 10^15 straight into the table: refused');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method,
    amount, amount_in_base_currency) VALUES (901, 5001, 5000, 1, 'payment', 'card', 2000000000000000, 0)$$), 'NUMBER_TOO_BIG',
  'F08 a payment row above 10^15 straight into the table: refused');

-- guard: every function that takes a quantity, a price or a cost by name checks it, so a new one cannot skip the rule
SELECT is((SELECT coalesce(string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND 'p_quantity' = ANY (p.proargnames) AND p.proname <> 'fn_check_quantity'
              AND p.prosrc !~ 'fn_check_quantity'
              AND p.prosrc !~ 'fn_record_movement\('), '', 'F08 guard: every function with a p_quantity input calls fn_check_quantity');
SELECT is((SELECT coalesce(string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1), '') FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.proargnames && ARRAY['p_price', 'p_cost', 'p_total_cost']
              AND p.prosrc !~ 'fn_check_amount'), '', 'F08 guard: every function with a price or cost input calls fn_check_amount');
SELECT is(atk.drift(), '', 'F08 every cache still matches its rows');

-- NL20 (0348): batches each within the limit whose sum is not: the product's stock, and the invoice's total in either currency.
-- Fails before 0348: SQLSTATE 22003, "numeric field overflow", which the screens showed as "Something went wrong".
SELECT atk.bought(atk.owner(903), 5000, '{"en":"Sand","ar":"-","syr":"-","ku":"-"}', 'kg') AS nl20 \gset
SELECT atk.allowed(atk.owner(903), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 99999999999, 0, 'production')$$, :nl20), 'NL20 allowed: the largest batch');
SELECT atk.refused(atk.owner(903), format($$SELECT public.receive_stock(gen_random_uuid(), %s, 99999999999, 0, 'production')$$, :nl20), 'NUMBER_TOO_BIG', 'NL20 a second one: the stock would pass the limit');
SELECT (atk.val(atk.owner(903), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5001)') ->> 'id_invoice')::bigint AS nl20i \gset
SELECT atk.refused(atk.owner(903), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 100000, 1000000000000000, 'purchase', %s)$$, :nl20i), 'NUMBER_TOO_BIG',
  'NL20 a dollar batch worth more than the limit in dinars');
SELECT (atk.val(atk.owner(903), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)') ->> 'id_invoice')::bigint AS nl20j \gset
SELECT atk.allowed(atk.owner(903), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 900000000000000, 'purchase', %s)$$, :nl20j), 'NL20 allowed: a batch within the limit');
SELECT atk.refused(atk.owner(903), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 900000000000000, 'purchase', %s)$$, :nl20j), 'NUMBER_TOO_BIG', 'NL20 a second one: the invoice would pass the limit');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/72_money_back_removed_customer.sql — CLEAR ERRORS for MONEY BACK (0252): money given back on a bill whose
-- debt was forgiven comes off what was forgiven (fn_money_back step 3). While the customer is active it works; once the
-- customer was removed, refund_bill and return_items answer CUSTOMER_REMOVED and save nothing.
-- Fails before 0252: step 3's first row gave the removed customer a debt for a moment, and the table's
-- business_customer_removed_no_debt_check refused it with a raw error ("Something went wrong").
-- Restaurant 901: open bill 5001 with one cola (1,500); business customer 5000 'Ahmed'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- MR01 bill 5001 goes on Ahmed's tab, and the owner forgives it
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5001, ''debt'', p_id_business_customer => 5000)',
  'MR01 setup: bill 5001 goes on Ahmed''s tab');
SELECT atk.allowed(atk.owner(901), $$SELECT public.write_off_debt(gen_random_uuid(), 5000, 5001, 1500, 'forgiven')$$,
  'MR01 setup: the owner forgives Ahmed''s 1,500');

-- MR02 allowed: while Ahmed is active, money back comes off what was forgiven, and he still owes nothing
SELECT is(atk.val(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5001, 500, 'cash', 'cold food')$$) -> 'money_back' ->> 'forgiven',
  '500', 'MR02 allowed: a refund of 500 comes off what was forgiven');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 0::numeric, 'MR02 Ahmed still owes 0');

-- MR03 Ahmed is removed; money back on his forgiven bill now says so
SELECT atk.allowed(atk.owner(901), 'SELECT public.update_business_customer(5000, ''Ahmed'', NULL, NULL, false, true)',
  'MR03 setup: Ahmed is removed (he owes nothing)');
SELECT atk.refused(atk.owner(901), $$SELECT public.refund_bill(gen_random_uuid(), 5001, 500, 'cash', 'cold food')$$,
  'CUSTOMER_REMOVED', 'MR03 refund_bill on a removed customer''s forgiven bill (before 0252: a raw check_violation)');
SELECT atk.refused(atk.owner(901), format($$SELECT public.return_items(gen_random_uuid(), 5001, '[{"id_reservation_order":%s,"quantity":1}]',
    true, 'cash', 'brought back')$$,
    (SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5001 AND parent_order_id IS NULL AND NOT is_deleted LIMIT 1)),
  'CUSTOMER_REMOVED', 'MR03 return_items on a removed customer''s forgiven bill (before 0252: a raw check_violation)');

SELECT is(atk.drift(), '', 'MR01-MR03 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

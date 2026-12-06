-- sql_test/attack/62_customer_names.sql — category N35 (0233, 0234): two customers of one business never share a name,
-- capitals and spaces at the ends ignored (CUSTOMER NAME RULE). Every way a name is saved is tried: adding by hand, a
-- rename, an app customer linked from a join, and a row written straight into the table past the functions. No number is
-- ever added to a name: a taken name is refused, and staff type the full name. 901 and 902 both have "Ahmed" (_setup).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- adding by hand: the same name in any capitals, with spaces around it, is refused and saves nothing
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Ahmed', NULL)$$, 'CUSTOMER_NAME_TAKEN', 'N35 a new customer with a name in use');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('  aHMED ', '07799999999')$$, 'CUSTOMER_NAME_TAKEN', 'N35 the same name in other capitals and spaces');
-- a phone already used still finds its customer, whatever name is typed (BUSINESS_CUSTOMER — FIND OR CREATE)
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('ahmed', '07700000000')$$) ->> 'id')::bigint, 5000::bigint,
          'N35 the phone of Ahmed finds Ahmed, not a refusal');
-- the full name is a new customer
SELECT atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Ahmed Karim', NULL)$$) ->> 'id' AS karim \gset
SELECT is((SELECT name FROM public.business_customer WHERE id_business = 901 AND id = :karim), 'Ahmed Karim', 'N35 the full name is saved as typed, no number added');
-- another business may have the same names
SELECT atk.allowed(atk.owner(902), $$SELECT public.find_or_create_business_customer('Ahmed Karim', NULL)$$, 'N35 902 may also have an Ahmed Karim');

-- a rename to a name in use is refused; keeping one's own name, or changing only its capitals, is not
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.update_business_customer(%s, 'AHMED', NULL, NULL, true, false)$$, :karim), 'CUSTOMER_NAME_TAKEN', 'N35 a rename to a name in use');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_business_customer(%s, 'ahmed karim', NULL, 'note', true, false)$$, :karim), 'N35 a change of its own capitals');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.update_business_customer(5000, 'Ahmed', '07700000000', 'regular', true, false)$$, 'N35 Ahmed keeps his own name');

-- a removed customer's name is free again
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_business_customer(%s, 'ahmed karim', NULL, NULL, false, true)$$, :karim), 'N35 setup: Ahmed Karim is removed');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Ahmed Karim', NULL)$$, 'N35 the name of a removed customer can be given again');

-- an app customer linked from a join: the account's name, unless taken; then staff type the full name
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('customer C1', NULL)$$, 'N35 setup: a customer by hand with c1''s account name');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c1')), 'CUSTOMER_NAME_TAKEN', 'N35 an app customer whose account name is in use');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.find_or_create_app_business_customer(%s, 'Ahmed')$$, atk.ctx('join_c1')), 'CUSTOMER_NAME_TAKEN', 'N35 an app customer given a typed name in use');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.find_or_create_app_business_customer(%s, %L)$$, atk.ctx('join_c1'), repeat('x', 201)), 'INVALID_VALUE', 'N35 a typed name of 201 letters');
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.find_or_create_app_business_customer(%s, '  Customer C1 Saleh ')$$, atk.ctx('join_c1'))) ->> 'id' AS c1 \gset
SELECT is((SELECT name || '|' || id_customer FROM public.business_customer WHERE id_business = 901 AND id = :c1),
          'Customer C1 Saleh|' || atk.c(1), 'N35 the app customer is linked under the full name staff typed');
-- found again by the account, whatever name is typed the second time
SELECT is((atk.val(atk.staff(901, 5003), format($$SELECT public.find_or_create_app_business_customer(%s, 'Ahmed')$$, atk.ctx('join_c1'))) ->> 'id')::bigint, :c1::bigint,
          'N35 the linked app customer is found again, not refused');
SELECT is((atk.val(atk.staff(901, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c2'))) ->> 'id') IS NOT NULL, true,
          'N35 an app customer whose account name is free keeps it');

-- the table itself refuses a look-alike, past every function (DATABASE IS THE GATE RULE)
SELECT throws_ok(format('INSERT INTO public.business_customer (id_business, name) VALUES (901, %L)', n), '23505', NULL, 'N35 table: ' || why)
  FROM (VALUES ('Ahmed', 'the same name'), ('AHMED', 'other capitals'), (' ahmed ', 'spaces around it')) v(n, why);
SELECT throws_ok(format('UPDATE public.business_customer SET name = ''ahmed'' WHERE id_business = 901 AND id = %s', :c1), '23505', NULL, 'N35 table: a rename to a name in use');
SELECT lives_ok($$INSERT INTO public.business_customer (id_business, name, is_active, is_deleted, deleted_at) VALUES (901, 'Ahmed', false, true, now())$$,
                'N35 table: a removed row may carry a name in use');

SELECT * FROM finish();
ROLLBACK;

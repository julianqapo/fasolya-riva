-- sql_test/attack/76_money_fixes_0267.sql — five money fixes of 2026-12-09, each tried the way it went wrong:
--   MF01 (0268, WRITE-OFF PERMISSION RULE): cancelling a write-off needs 'corrections' too, not only 'cancel_payment'.
--   MF02 (0269, CURRENCY OFF RULE): a cancel cannot put money back into a currency that is turned off.
--   MF03 (0270, CORRECTION CHECKED AT THE END RULE): a correction checks the drawer and the tips once, on its final result.
--   MF04 (0271, CORRECTION RATE RULE): a corrected amount in the same currency keeps the row's own rate.
--   MF05 (0267, LOCK BEFORE READ RULE): ask_for_bill takes the business lock first, before the seat and the bill; a guard
--        over the catalog: no customer function locks a bill before the business lock.
-- Each "fails before" line names what the old code did. Cloud database (ask_for_bill is cloud only).
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); dish 5001 at 15,000; business customer 5000 Ahmed;
-- staff 5002 'nobody', 5003 'all'. Clinic 902: c3 seated on its bill 5000.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a new takeaway bill with one 15,000 dish
CREATE FUNCTION pg_temp.bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.row_of(p_bill bigint, p_type text) RETURNS bigint LANGUAGE sql AS
  $$ SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = p_bill AND type::text = p_type
       AND id_reversed_transaction IS NULL AND NOT is_change $$;
CREATE FUNCTION pg_temp.sum_of(p_bill bigint, p_type text) RETURNS numeric LANGUAGE sql AS
  $$ SELECT COALESCE(sum(amount_in_base_currency), 0) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill AND type::text = p_type $$;
-- a write straight into the table as its owner, past every function: 'saved', or the code it was refused with
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;
-- empties a currency's drawer through the real function (cash taken out)
CREATE FUNCTION pg_temp.empty_drawer(p_cur bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v numeric;
BEGIN
  SELECT balance INTO v FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur;
  IF v > 0 THEN
    PERFORM atk.val(atk.owner(901), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, %s)', -v, p_cur));
  END IF;
END $$;

-- ---------------------------------------------------------------- MF01 cancelling a write-off needs 'corrections'
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5002, (SELECT id FROM public.access_list WHERE code = 'cancel_payment'), true)$$,
  'MF01 setup: 5002 may cancel payments, nothing more');
-- a debt forgiven: Ahmed's 15,000 written off
SELECT pg_temp.bill() AS mf1a \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :mf1a),
  'MF01 setup: a 15,000 bill closed on Ahmed''s debt');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.write_off_debt(gen_random_uuid(), 5000, %s, 15000, 'moved away')$$, :mf1a),
  'MF01 setup: the owner forgives it');
SELECT atk.refused(atk.staff(901, 5002), format('SELECT public.cancel_transaction(%s)', pg_temp.row_of(:mf1a, 'debt_write_off')),
  'NO_PERMISSION', 'MF01 cancel_payment alone cannot take back a forgiven debt (fails before 0268: Ahmed owed 15,000 again)');
SELECT is(public.fn_bill_open_debt(901, :mf1a, 5000), 0::numeric, 'MF01 Ahmed still owes nothing');
-- a bill written off
SELECT pg_temp.bill() AS mf1b \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'complaint')$$, :mf1b),
  'MF01 setup: the owner writes a 15,000 bill off');
SELECT atk.refused(atk.staff(901, 5002), format('SELECT public.cancel_transaction(%s)', pg_temp.row_of(:mf1b, 'write_off')),
  'NO_PERMISSION', 'MF01 cancel_payment alone cannot cancel a bill''s write-off (fails before 0268: allowed)');
-- the same login still cancels a plain payment, and 'corrections' cancels a write-off
SELECT pg_temp.bill() AS mf1c \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1000, 5000, 'cash')$$, :mf1c),
  'MF01 setup: 1,000 cash on an open bill');
SELECT atk.allowed(atk.staff(901, 5002), format('SELECT public.cancel_transaction(%s)', pg_temp.row_of(:mf1c, 'payment')),
  'MF01 allowed: cancel_payment still cancels a payment');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.cancel_transaction(%s)', pg_temp.row_of(:mf1a, 'debt_write_off')),
  'MF01 allowed: a login with corrections takes the forgiving back');
SELECT is(public.fn_bill_open_debt(901, :mf1a, 5000), 15000::numeric, 'MF01 ... and Ahmed owes the 15,000 again');
SELECT is(atk.drift(), '', 'MF01 every cache still matches its rows');

-- ---------------------------------------------------------------- MF02 no money into a currency turned off
SELECT (atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'Plumbing')$$) ->> 'id')::bigint AS mf2t \gset
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 20, 5001)', 'MF02 setup: $20 put in the drawer');
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 20, 5001, 'cash', NULL, 'Plumber')$$, :mf2t)) ->> 'id')::bigint AS mf2e \gset
SELECT pg_temp.empty_drawer(5001);
SELECT symbol AS usd_symbol FROM public.currency WHERE id_business = 901 AND id = 5001 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(5001, 'USD', %L, false)$$, :'usd_symbol'),
  'MF02 setup: nothing left in dollars, dollars turned off');
SELECT atk.refused(atk.owner(901), format($$SELECT public.cancel_expenditure(%s, 'plumber never came')$$, :mf2e),
  'CURRENCY_INACTIVE', 'MF02 a $20 expense cancelled into dollars turned off (fails before 0269: $20 nobody could take out)');
SELECT is(pg_temp.direct('UPDATE public.business_summary SET balance = 20 WHERE id_business = 901 AND id_currency = 5001'), 'CURRENCY_INACTIVE',
  'MF02 the same, written straight into the table');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(5001, 'USD', %L, true)$$, :'usd_symbol'), 'MF02 dollars on again');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_expenditure(%s, 'plumber never came')$$, :mf2e),
  'MF02 allowed: with dollars on, the expense is cancelled');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), 20::numeric(19,3),
  'MF02 ... and the $20 is back where "Take out" reaches it');
SELECT pg_temp.empty_drawer(5001);
SELECT is(atk.drift(), '', 'MF02 every cache still matches its rows');

-- ---------------------------------------------------------------- MF03 a correction is checked on its final result
-- a 5,000 cash debt payment saved on Ahmed, paid really by Omar; the drawer emptied before it is fixed
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.find_or_create_business_customer('Omar')$$) ->> 'id')::bigint AS omar \gset
SELECT pg_temp.bill() AS mf3a \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split',
    p_debts => '[{"id_business_customer":5000,"amount":10000},{"id_business_customer":%s,"amount":5000}]')$$, :mf3a, :omar),
  'MF03 setup: a 15,000 bill on Ahmed''s (10,000) and Omar''s (5,000) tab');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 5000, 5000, 'cash')$$, :mf3a),
  'MF03 setup: 5,000 cash saved as Ahmed''s, but Omar paid it');
SELECT pg_temp.empty_drawer(5000);
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, 'Omar paid it')$$,
  (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :mf3a AND type = 'debt_payment'
      AND id_business_customer = 5000 AND id_reversed_transaction IS NULL), :omar),
  'MF03 allowed: moved to Omar with the drawer empty (fails before 0270: INSUFFICIENT_FUNDS, drawer −5,000 halfway)');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), 0::numeric(19,3), 'MF03 the drawer ends at 0');
-- a cash tip already handed out, fixed to card
SELECT pg_temp.bill() AS mf3b \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash', p_tip_amount => 5000)$$, :mf3b),
  'MF03 setup: 15,000 cash for a 15,000 bill, and 5,000 cash more as a tip');
SELECT atk.allowed(atk.owner(901), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, 5000, true)',
  -(SELECT tips FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000)), 'MF03 setup: every tip handed out');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, NULL, NULL, NULL, 'the tip was by card')$$,
  pg_temp.row_of(:mf3b, 'tip')),
  'MF03 allowed: the tip fixed to card (fails before 0270: TIPS_EXCEEDED, tips −5,000 halfway)');
SELECT is((SELECT tips FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), 0::numeric(19,3), 'MF03 tips end at 0');
-- the end check still refuses a fix that leaves the drawer below 0
SELECT pg_temp.empty_drawer(5000);
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, NULL, NULL, NULL, 'was card')$$,
  pg_temp.row_of(:mf3b, 'payment')), 'INSUFFICIENT_FUNDS', 'MF03 a 15,000 cash payment fixed to card with the drawer empty');
SELECT ok(COALESCE(current_setting('app.money_check_at_end', true), '') <> 'on', 'MF03 the guards are back on after a correction');
SELECT is(atk.drift(), '', 'MF03 every cache still matches its rows');

-- ---------------------------------------------------------------- MF04 a corrected amount keeps its own rate
SELECT pg_temp.bill() AS mf4 \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 11.46, 5001, 'card')$$, :mf4),
  'MF04 setup: $11.46 by card closes a 15,000 bill at 1,310');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_exchange_rate(5001, 1320, 'base_per_unit')$$, 'MF04 setup: the dollar is now 1,320');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 11, 'write_off', 'it was $11')$$,
  pg_temp.row_of(:mf4, 'payment')), 'MF04 the amount fixed to $11, the 590 short written off');
SELECT is((SELECT exchange_rate FROM public.reservation_transaction WHERE id = pg_temp.row_of(:mf4, 'payment') AND id_business = 901),
  1310::numeric, 'MF04 the copy keeps 1,310 (fails before 0271: 1,320)');
SELECT is(pg_temp.sum_of(:mf4, 'write_off'), 590::numeric(19,3), 'MF04 15,000 − $11 × 1,310 = 590 written off (fails before 0271: 480)');
SELECT is(atk.drift(), '', 'MF04 every cache still matches its rows');

-- ---------------------------------------------------------------- MF05 ask_for_bill takes the business lock first
UPDATE public.business SET closed_at = now() WHERE id = 902;   -- setup: clinic 902 closed (as its owner would, by hand here)
SELECT isnt((SELECT closed_at FROM public.business WHERE id = 902), NULL, 'MF05 setup: clinic 902 is closed');
SELECT atk.refused(atk.cust(atk.c(3)), 'SELECT public.ask_for_bill(902)', 'BUSINESS_CLOSED', 'MF05 c3 asks a closed business for the bill');
-- guard: a customer function that locks a bill (reservation ... FOR UPDATE) takes the business lock (fn_block_on_lockdown)
-- before it, the lock order every staff writer keeps; otherwise the two wait on each other and Postgres cancels one
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosrc LIKE '%fn_customer_login%'
              AND p.prosrc ~ 'FROM public\.reservation\s+WHERE[^;]*FOR UPDATE'
              AND NOT (strpos(p.prosrc, 'fn_block_on_lockdown')
                       BETWEEN 1 AND strpos(p.prosrc, substring(p.prosrc FROM 'FROM public\.reservation\s+WHERE[^;]*FOR UPDATE')))),
  NULL, 'MF05 every customer function takes the business lock before a bill (fails before 0267: ask_for_bill)');

SELECT * FROM finish();
ROLLBACK;

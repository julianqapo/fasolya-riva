-- sql_test/attack/70_currency_off_with_money.sql — CURRENCY OFF RULE (0250): a currency stops being offered only while its
-- drawer cash, tips and supplier debt are all 0. Taking cash out, handing out tips and paying an invoice take only an offered
-- currency, so money left in a currency turned off could not be moved. Each refusal saves nothing; written straight into the
-- table, past update_currency, it is refused too (DATABASE IS THE GATE). Once everything is moved out it turns off, and on again.
-- Fails before 0250: the first update_currency below turned dollars off with $200 in the drawer.
-- Restaurant 901: base IQD 5000, USD 5001 (1 USD = 1,310 IQD); open bill 5000 with one cola; supplier 5000.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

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
SELECT symbol AS usd_symbol FROM public.currency WHERE id_business = 901 AND id = 5001 \gset
SELECT format($$SELECT public.update_currency(5001, 'USD', %L, false)$$, :'usd_symbol') AS usd_off \gset
SELECT format($$SELECT public.update_currency(5001, 'USD', %L, true)$$, :'usd_symbol') AS usd_on \gset

-- CO01 cash: $200 put in the drawer
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 200, 5001)', 'CO01 setup: $200 put in the drawer');
SELECT atk.refused(atk.owner(901), :'usd_off', 'CURRENCY_HAS_MONEY', 'CO01 dollars turned off with $200 in the drawer (before 0250: allowed)');
SELECT is(pg_temp.direct('UPDATE public.currency SET is_active = false WHERE id_business = 901 AND id = 5001'), 'CURRENCY_HAS_MONEY',
  'CO01 the same, written straight into the table');

-- CO02 tips: a $1 tip on a card payment adds no cash, only tips
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5000, 2, 5001, 'card', 0, NULL, 1)$$,
  'CO02 setup: $2 by card, $1 of it a tip');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), -200, 5001)', 'CO02 setup: the $200 taken out');
SELECT is((SELECT array[balance, tips] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), array[0, 1]::numeric[],
  'CO02 setup: no dollar left in the drawer, $1 of tips to hand out');
SELECT atk.refused(atk.owner(901), :'usd_off', 'CURRENCY_HAS_MONEY', 'CO02 dollars turned off with $1 of tips not handed out');
SELECT is(pg_temp.direct('UPDATE public.currency SET is_active = false WHERE id_business = 901 AND id = 5001'), 'CURRENCY_HAS_MONEY',
  'CO02 the same, written straight into the table');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 1, 5001)', 'CO02 setup: $1 put in for the tips');
SELECT atk.allowed(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), -1, 5001, true)', 'CO02 setup: the $1 tip handed out');

-- CO03 supplier debt: a dollar invoice for $10 of cola, not paid yet
SELECT (atk.val(atk.owner(901), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5001)') ->> 'id_invoice')::bigint AS inv \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 10, 'purchase', %s)$$, :inv),
  'CO03 setup: one cola received for $10 on a dollar invoice');
SELECT atk.refused(atk.owner(901), :'usd_off', 'CURRENCY_HAS_MONEY', 'CO03 dollars turned off while the supplier is owed $10');
SELECT is(pg_temp.direct('UPDATE public.currency SET is_active = false WHERE id_business = 901 AND id = 5001'), 'CURRENCY_HAS_MONEY',
  'CO03 the same, written straight into the table');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 10, 5001, 'transfer')$$, :inv),
  'CO03 setup: the supplier paid $10 by transfer');

-- CO04 nothing left in dollars: turned off, and back on
SELECT is((SELECT array[balance, tips, debt] FROM public.business_summary WHERE id_business = 901 AND id_currency = 5001), array[0, 0, 0]::numeric[],
  'CO04 setup: no cash, no tips, no supplier debt in dollars');
SELECT atk.allowed(atk.owner(901), :'usd_off', 'CO04 allowed: dollars turned off once nothing is left in them');
SELECT is((SELECT is_active FROM public.currency WHERE id_business = 901 AND id = 5001), false, 'CO04 dollars are off');
SELECT atk.refused(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 5, 5001)', 'NOT_FOUND',
  'CO04 a currency turned off takes no new cash');
SELECT atk.allowed(atk.owner(901), :'usd_on', 'CO04 allowed: turned back on at any time');
SELECT is(atk.drift(), '', 'CO01-CO04 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

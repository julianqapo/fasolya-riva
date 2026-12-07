-- sql_test/attack/66_money_cancel_twice.sql — REVERSAL RULE and LOCK BEFORE READ RULE for cash in / out and expenses
-- (0246). cancel_add_take_money and cancel_expenditure lock no row: the business lock keeps two cancels in order, and
-- UNIQUE (id_business, id_reversed_transaction) holds "cancelled once" on the table. Attacks: cancel the same row twice,
-- cancel the cancellation, cancel another business's row, and a second reversal written straight into each table, past
-- the function. Each must be refused and save nothing.
-- Restaurant 901: base IQD 5000; Café 902 has its own rows with the same ids.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;

-- MC01 cash in, cancelled once, is allowed; a second cancel and a cancel of the cancellation are refused
SELECT (atk.val(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 50000, 5000)') ->> 'id')::bigint AS cash \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.cancel_add_take_money(%s, 'typed twice')$$, :cash)) ->> 'id')::bigint AS cash_back \gset
SELECT is((SELECT trim_scale(amount) FROM public.add_take_money WHERE id_business = 901 AND id = :cash_back), '-50000',
  'MC01 the cancellation takes the 50,000 back out');
SELECT atk.refused(atk.owner(901), format('SELECT public.cancel_add_take_money(%s)', :cash), 'ALREADY_CANCELLED',
  'MC01 cancel the same cash in twice');
SELECT atk.refused(atk.owner(901), format('SELECT public.cancel_add_take_money(%s)', :cash_back), 'ALREADY_A_REVERSAL',
  'MC01 cancel the cancellation');
SELECT atk.refused(atk.owner(902), format('SELECT public.cancel_add_take_money(%s)', :cash), 'NOT_FOUND',
  'MC01 cancel another business''s cash in');

-- MC02 the same for an expense, paid from a float put in the drawer first
SELECT atk.val(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)');
SELECT (atk.val(atk.owner(901), 'SELECT public.create_expenditure_type(gen_random_uuid(), ''gas'')') ->> 'id')::bigint AS gas \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 20000, 5000, 'cash', NULL, 'Ali')$$, :gas))
  ->> 'id')::bigint AS ex \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.cancel_expenditure(%s, 'wrong type')$$, :ex)) ->> 'id')::bigint AS ex_back \gset
SELECT atk.refused(atk.owner(901), format('SELECT public.cancel_expenditure(%s)', :ex), 'ALREADY_CANCELLED',
  'MC02 cancel the same expense twice');
SELECT atk.refused(atk.owner(901), format('SELECT public.cancel_expenditure(%s)', :ex_back), 'ALREADY_A_REVERSAL',
  'MC02 cancel the cancellation');
SELECT atk.refused(atk.owner(902), format('SELECT public.cancel_expenditure(%s)', :ex), 'NOT_FOUND',
  'MC02 cancel another business''s expense');

-- MC03 DATABASE IS THE GATE: a second reversal written straight into the table, the way a cancel that skipped the
-- business lock would write it, is refused by the UNIQUE (23505)
SELECT is(pg_temp.direct(format($$INSERT INTO public.add_take_money (id_business, id_currency, exchange_rate, id_staff, amount,
    amount_in_base_currency, id_reversed_transaction) SELECT 901, id_currency, 1, id_staff, -amount, 0, id FROM public.add_take_money
    WHERE id_business = 901 AND id = %s$$, :cash)), '23505', 'MC03 a second reversal of the cash in, past the function');
SELECT is(pg_temp.direct(format($$INSERT INTO public.expenditure (id_business, id_expenditure_type, id_currency, exchange_rate, amount,
    amount_in_base_currency, payment_method, id_staff, recipient_name, id_reversed_transaction)
    SELECT 901, id_expenditure_type, id_currency, 1, -amount, 0, payment_method, id_staff, 'x', id FROM public.expenditure
    WHERE id_business = 901 AND id = %s$$, :ex)), '23505', 'MC03 a second reversal of the expense, past the function');
SELECT is((SELECT count(*)::int FROM public.add_take_money WHERE id_business = 901 AND id_reversed_transaction = :cash)
        + (SELECT count(*)::int FROM public.expenditure WHERE id_business = 901 AND id_reversed_transaction = :ex), 2,
  'MC03 each row has exactly one cancellation');
SELECT is(atk.drift(), '', 'MC03 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

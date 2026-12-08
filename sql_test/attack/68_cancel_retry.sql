-- sql_test/attack/68_cancel_retry.sql — REQUEST KEY RULE for the four other cancels (0248): cancel_movement,
-- cancel_invoice_transaction, cancel_expenditure and cancel_add_take_money take a request key, as cancel_transaction does
-- since 0231. "Try again" with the same key after a lost reply returns the first result instead of ALREADY_CANCELLED and
-- saves nothing again; the same key on another row is refused (REQUEST_KEY_REUSED); a new tap on a cancelled row is still
-- ALREADY_CANCELLED; a login without the right is refused before the key is saved; an app with no key still cancels.
-- Fails before 0248: none of the four took a key, so the first call here ends the file.
-- Restaurant 901: base IQD 5000; cola batch 5000 (7 at 750) on invoice 5000.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- every check, for one cancel function: p_a and p_b are two rows it may cancel, p_table / p_col where its reversal points back
CREATE FUNCTION pg_temp.retry(p_fn text, p_a bigint, p_b bigint, p_table text, p_col text, p_label text) RETURNS SETOF text
LANGUAGE plpgsql AS $f$
DECLARE k uuid := gen_random_uuid(); v_first text; n int;
BEGIN
  v_first := atk.val(atk.owner(901), format($$SELECT public.%I(%s, 'typed twice', p_request_key => %L)$$, p_fn, p_a, k))::text;
  RETURN NEXT is(atk.val(atk.owner(901), format($$SELECT public.%I(%s, 'typed twice', p_request_key => %L)$$, p_fn, p_a, k))::text,
    v_first, p_label || ' Try again with the same key returns the first result (before 0248: ALREADY_CANCELLED)');
  EXECUTE format('SELECT count(*)::int FROM public.%I WHERE id_business = 901 AND %I = %s', p_table, p_col, p_a) INTO n;
  RETURN NEXT is(n, 1, p_label || ' one cancellation, never two');
  RETURN NEXT atk.refused(atk.owner(901), format($$SELECT public.%I(%s, 'other', p_request_key => %L)$$, p_fn, p_b, k),
    'REQUEST_KEY_REUSED', p_label || ' the same key on another row');
  RETURN NEXT atk.refused(atk.owner(901), format($$SELECT public.%I(%s, 'again', p_request_key => %L)$$, p_fn, p_a, gen_random_uuid()),
    'ALREADY_CANCELLED', p_label || ' a new tap on a cancelled row');
  RETURN NEXT atk.refused(atk.staff(901, 5002), format($$SELECT public.%I(%s, 'no right', p_request_key => %L)$$, p_fn, p_b, gen_random_uuid()),
    'NO_PERMISSION', p_label || ' a login without the right, with a key');
  RETURN NEXT atk.allowed(atk.owner(901), format($$SELECT public.%I(%s, 'old app')$$, p_fn, p_b),
    p_label || ' allowed: an app with no key still cancels (Going back)');
END $f$;

-- CR01 a stock loss: two damaged colas
SELECT (atk.val(atk.owner(901), 'SELECT public.record_damage(gen_random_uuid(), 5000, 1)') ->> 'id')::bigint AS m1 \gset
SELECT (atk.val(atk.owner(901), 'SELECT public.record_damage(gen_random_uuid(), 5000, 1)') ->> 'id')::bigint AS m2 \gset
SELECT pg_temp.retry('cancel_movement', :m1, :m2, 'product_finish_movement', 'id_reversed_movement', 'CR01');

-- CR02 a supplier payment: two transfers on invoice 5000
SELECT (atk.val(atk.owner(901), $$SELECT public.record_invoice_payment(gen_random_uuid(), 5000, 'payment', 1000, 5000, 'transfer')$$) ->> 'id')::bigint AS i1 \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.record_invoice_payment(gen_random_uuid(), 5000, 'payment', 2000, 5000, 'transfer')$$) ->> 'id')::bigint AS i2 \gset
SELECT pg_temp.retry('cancel_invoice_transaction', :i1, :i2, 'invoice_transaction', 'id_reversed_transaction', 'CR02');

-- CR03 an expense: two transfers
SELECT (atk.val(atk.owner(901), 'SELECT public.create_expenditure_type(gen_random_uuid(), ''gas'')') ->> 'id')::bigint AS gas \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 20000, 5000, 'transfer', NULL, 'Ali')$$, :gas)) ->> 'id')::bigint AS e1 \gset
SELECT (atk.val(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 30000, 5000, 'transfer', NULL, 'Ali')$$, :gas)) ->> 'id')::bigint AS e2 \gset
SELECT pg_temp.retry('cancel_expenditure', :e1, :e2, 'expenditure', 'id_reversed_transaction', 'CR03');

-- CR04 cash in: two
SELECT (atk.val(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 50000, 5000)') ->> 'id')::bigint AS c1 \gset
SELECT (atk.val(atk.owner(901), 'SELECT public.record_add_take_money(gen_random_uuid(), 60000, 5000)') ->> 'id')::bigint AS c2 \gset
SELECT pg_temp.retry('cancel_add_take_money', :c1, :c2, 'add_take_money', 'id_reversed_transaction', 'CR04');

SELECT is(atk.drift(), '', 'CR01-CR04 every cache still matches its rows');

SELECT * FROM finish();
ROLLBACK;

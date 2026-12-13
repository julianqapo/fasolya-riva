-- sql_test/attack/101_my_history.sql — the customer app's History filters (0312): list_my_visits lists the closed bills the
-- customer was on, all, unpaid (a debt put on THIS customer still owed) or paid, and by the days the bill closed, each visit
-- with this customer's own debt only. Owner, 2026-12-13: a debt on someone else who shared the table never makes it unpaid.
-- Restaurant 901: bill 5000 (table 5, a cola of 1,500) with c1 seated; c5 joins it, 500 is paid in cash, 1,000 goes on c1.
-- Categories A (another customer, another business), D (not signed in, staff), F (bad values), P (privacy).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.v(p_who uuid, p_args text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val(atk.cust(p_who), 'SELECT public.list_my_visits(' || p_args || ')') -> 'visits' $f$;
-- the bills listed, in order
CREATE FUNCTION pg_temp.ids(p jsonb) RETURNS text LANGUAGE sql AS
  $f$ SELECT COALESCE(string_agg(e ->> 'id_reservation', ' ' ORDER BY n), '') FROM jsonb_array_elements(p) WITH ORDINALITY x(e, n) $f$;

-- ── a real dinner: c5 joins c1's table, 500 cash, 1,000 on c1 after c1 confirmed it ──
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'MH setup: c5 joins bill 5000');
SELECT id AS j1 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = 5000 AND NOT is_discharged \gset
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), '0')), '', 'MH01 an open bill is not history yet');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 500, 5000, 'cash')$$, 'MH setup: 500 cash');
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1000)', :j1)) ->> 'id')::bigint AS r1 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :r1), 'MH setup: c1 confirms 1,000');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'split', p_debts => '[{"id_debt_request":%s,"amount":1000}]')$$, :r1),
  'MH setup: the bill closes, 1,000 on c1');

-- ---------------------------------------------------------------- MH02: unpaid is only the guest who owes (fails before 0312: no filter)
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), '0, ''unpaid''')), '5000', 'MH02 c1 owes on it: unpaid');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), '0, ''paid''')), '', 'MH02 so not paid for c1');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(5), '0, ''unpaid''')), '', 'MH02 (A) c5 shared the table, the debt is c1''s: never unpaid for c5');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(5), '0, ''paid''')), '5000', 'MH02 paid for c5');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(5), '0')), '5000', 'MH02 all, with the defaults: the visit');
SELECT is(pg_temp.v(atk.c(1), '0') -> 0 -> 'my_debt', '1000.000'::jsonb, 'MH02 c1''s own debt on it');
SELECT is(pg_temp.v(atk.c(1), '0') -> 0 -> 'my_owed', '1000.000'::jsonb, 'MH02 all of it still owed');
SELECT is(pg_temp.v(atk.c(5), '0') -> 0 -> 'my_debt', '0'::jsonb, 'MH02 (P) c5 never sees c1''s debt');

-- ---------------------------------------------------------------- MH03: the debt paid, the visit is paid
SELECT id AS b1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), %s, 5000, 1000, 5000, 'cash')$$, :b1), 'MH setup: c1 pays it');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), '0, ''unpaid''')), '', 'MH03 nothing owed: not unpaid');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), '0, ''paid''')), '5000', 'MH03 paid');
SELECT is(pg_temp.v(atk.c(1), '0') -> 0 -> 'my_owed', '0'::jsonb, 'MH03 nothing still owed, the debt still shown');

-- ---------------------------------------------------------------- MH04: the days it closed
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), format('0, %L, %L, %L', 'all', current_date - 1, current_date + 1))), '5000', 'MH04 days around today: the visit');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), format('0, %L, %L, NULL', 'all', current_date + 2))), '', 'MH04 from a day after: none');
SELECT is(pg_temp.ids(pg_temp.v(atk.c(1), format('0, %L, NULL, %L', 'all', current_date - 2))), '', 'MH04 up to a day before: none');

-- ---------------------------------------------------------------- MH05 (A, D, F): refused, and nobody else's
SELECT is(pg_temp.ids(pg_temp.v(atk.c(3), '0')), '', 'MH05 (A) c3 at another business never sees it');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.list_my_visits(' || a || ')', 'INVALID_VALUE', 'MH05 (F) bad values: ' || a)
  FROM (VALUES ('0, NULL'), ('0, ''owed'''), ('0, ''all'', current_date, current_date - 1')) v(a);
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.list_my_visits(0, ''unpaid'')', 'NO_PERMISSION', 'MH05 (D) a staff login');
SELECT atk.refused(atk.anon(), 'SELECT public.list_my_visits(0, ''unpaid'')', '42501', 'MH05 (D) not signed in');

SELECT * FROM finish();
ROLLBACK;

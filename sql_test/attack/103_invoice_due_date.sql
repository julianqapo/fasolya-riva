-- sql_test/attack/103_invoice_due_date.sql — a supplier invoice's due day and a supplier's page (0322): create_invoice takes
-- the day, set_invoice_due_date moves or clears it, and the invoice table refuses a day outside 2000 to 2199 and any change
-- to a removed supplier's invoice; list_supplier_invoices sorts, filters, counts and pages one supplier's invoices with
-- overdue, open and paid worked out from the business's own today, only for the supplier money permissions.
-- Fails before 0322: every call below is unknown (the column and the functions did not exist).
-- Restaurant 901: cola (product 5000), IQD (currency 5000, base), USD (5001, 1 USD = 1,310 IQD); staff 5003 has every
-- permission, 5001 'waiter' none of these. Al-Noor (supplier 5000) has invoice 5000 in 901 and in 902, the same ids.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a write straight into the tables, past every function: the error code it ends with, or 'saved' (then undone)
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state END;
  END;
END $f$;
CREATE FUNCTION pg_temp.list(p_claims jsonb, p_args text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val(p_claims, 'SELECT public.list_supplier_invoices(' || p_args || ')') $f$;
CREATE FUNCTION pg_temp.nums(p jsonb) RETURNS text LANGUAGE sql AS
  $f$ SELECT string_agg(r ->> 'inv_num', ',' ORDER BY o) FROM jsonb_array_elements(p -> 'rows') WITH ORDINALITY x(r, o) $f$;

SELECT public.fn_business_today(901) AS today \gset
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Fresh Farms', NULL)$$) ->> 'id')::bigint AS fresh \gset

-- ── DD01 create_invoice saves the day, logs it, and a "Try again" with the same key opens nothing more ──
SELECT gen_random_uuid() AS k1 \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(%L, %s, 5000, %L)$$, :'k1', :fresh, (:'today'::date - 5)))
  ->> 'id_invoice')::bigint AS a \gset
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 901 AND id = :a), :'today'::date - 5, 'DD01 the due day is saved');
SELECT is((SELECT details ->> 'due_date' FROM public.log WHERE id_business = 901 AND table_name = 'invoice' AND record_id = :a AND action = 'insert'),
  (:'today'::date - 5)::text, 'DD01 its Log row names the day');
SELECT is((atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(%L, %s, 5000, %L)$$, :'k1', :fresh, (:'today'::date - 5)))
  ->> 'id_invoice')::bigint, :a::bigint, 'DD01 Try again: the same invoice, none added');
SELECT is((SELECT count(*) FROM public.invoice WHERE id_business = 901 AND id_supplier = :fresh), 1::bigint, 'DD01 one invoice');
-- an app on the version before sends three inputs: still allowed, with no day
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :fresh)) ->> 'id_invoice')::bigint AS e \gset
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 901 AND id = :e), NULL::date, 'DD01 allowed: the three inputs of the version before, no day');

-- ── DD02 refused, nothing saved: a day outside 2000 to 2199, by the function and by the table ──
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000, '0202-12-01')$$, :fresh),
  'INVALID_VALUE', 'DD02 create_invoice with the year 0202');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, '2260-12-01')$$, :a),
  'INVALID_VALUE', 'DD02 set_invoice_due_date with the year 2260');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, 'infinity')$$, :a),
  'INVALID_VALUE', 'DD02 set_invoice_due_date with infinity');
SELECT is(pg_temp.direct(format($$UPDATE public.invoice SET due_date = '1999-12-31' WHERE id_business = 901 AND id = %s$$, :a)),
  '23514', 'DD02 a day of 1999 written straight into the table');

-- ── DD03 set_invoice_due_date moves it, logs it once, and the same day again changes nothing ──
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :a, (:'today'::date - 4)), 'DD03 allowed: the day moved');
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 901 AND id = :a), :'today'::date - 4, 'DD03 the new day is saved');
SELECT count(*) AS logs FROM public.log WHERE id_business = 901 AND table_name = 'invoice' AND record_id = :a \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :a, (:'today'::date - 4)), 'DD03 allowed: the same day again');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'invoice' AND record_id = :a), :logs::bigint,
  'DD03 the same day again writes no Log row');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, NULL)$$, :a), 'DD03 allowed: the day cleared');
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 901 AND id = :a), NULL::date, 'DD03 cleared');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :a, (:'today'::date - 5)), 'DD03 allowed: set again');

-- ── DD04 refused, nothing saved: no permission, another business, an invoice that does not exist ──
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :a, :'today'), 'NO_PERMISSION', 'DD04 a waiter moves the day');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :a, :'today'), 'NOT_FOUND', 'DD04 another business''s staff');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_invoice_due_date(987654321, '2026-12-01')$$, 'NOT_FOUND', 'DD04 no such invoice');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_invoice_due_date(NULL, '2026-12-01')$$, 'NOT_FOUND', 'DD04 no invoice given');
-- BUSINESS ISOLATION: 901's invoice 5000 gets a day; 902's invoice 5000 keeps none
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(5000, %L)$$, :'today'), 'DD04 allowed: 901''s invoice 5000');
SELECT is((SELECT due_date FROM public.invoice WHERE id_business = 902 AND id = 5000), NULL::date, 'DD04 902''s invoice 5000 is untouched');

-- ── DD05 the four invoices of Fresh Farms, one of each state ──
-- A: 100,000 IQD, due 5 days ago, nothing paid → overdue 5 days
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 100000, 'purchase', %s)$$, :a), 'DD05 setup: A');
-- B: $50 (65,500 IQD), due in 3 days → open
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5001, %L)$$, :fresh, (:'today'::date + 3)))
  ->> 'id_invoice')::bigint AS b \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 10, 50, 'purchase', %s)$$, :b), 'DD05 setup: B');
-- C: 20,000, no day, paid → paid
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :fresh)) ->> 'id_invoice')::bigint AS c \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 2, 20000, 'purchase', %s)$$, :c), 'DD05 setup: C');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 20000, 5000, 'card')$$, :c), 'DD05 setup: C paid');
-- D: 30,000, due yesterday but paid in full → paid, never overdue
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000, %L)$$, :fresh, (:'today'::date - 1)))
  ->> 'id_invoice')::bigint AS d \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 3, 30000, 'purchase', %s)$$, :d), 'DD05 setup: D');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 30000, 5000, 'card')$$, :d), 'DD05 setup: D paid');
-- the empty invoice of DD01 (no day, nothing on it) counts as paid: it owes nothing
SELECT (SELECT inv_num FROM public.invoice WHERE id_business = 901 AND id = :a) AS na, (SELECT inv_num FROM public.invoice WHERE id_business = 901 AND id = :b) AS nb,
       (SELECT inv_num FROM public.invoice WHERE id_business = 901 AND id = :c) AS nc, (SELECT inv_num FROM public.invoice WHERE id_business = 901 AND id = :d) AS nd,
       (SELECT inv_num FROM public.invoice WHERE id_business = 901 AND id = :e) AS ne \gset

SELECT pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'number', false, 0$$, :fresh)) AS every \gset
SELECT is(:'every'::jsonb -> 'counts', '{"all": 5, "open": 1, "paid": 3, "overdue": 1}'::jsonb, 'DD05 the count of each state');
SELECT is((:'every'::jsonb ->> 'bought')::numeric, 215500::numeric, 'DD05 bought: 100,000 + $50 at 1,310 + 20,000 + 30,000');
SELECT is((:'every'::jsonb ->> 'paid')::numeric, 50000::numeric, 'DD05 paid: 20,000 + 30,000');
SELECT is((:'every'::jsonb ->> 'due')::numeric, 165500::numeric, 'DD05 due: what the business owes them, as the Suppliers table shows');
SELECT is((:'every'::jsonb ->> 'overdue_due')::numeric, 100000::numeric, 'DD05 still owed on the overdue ones');
SELECT is(:'every'::jsonb ->> 'today', :'today', 'DD05 the business''s own today');
SELECT is((SELECT r ->> 'status' || ' ' || (r ->> 'days_late') || ' ' || ((r ->> 'left')::numeric)::bigint FROM jsonb_array_elements(:'every'::jsonb -> 'rows') r
            WHERE (r ->> 'id')::bigint = :a), 'overdue 5 100000', 'DD05 A: overdue 5 days, 100,000 left');
SELECT is((SELECT (r ->> 'status') || ' ' || COALESCE(r ->> 'days_late', '-') || ' ' || ((r ->> 'left')::numeric)::bigint || ' ' || (r ->> 'id_currency')
            FROM jsonb_array_elements(:'every'::jsonb -> 'rows') r WHERE (r ->> 'id')::bigint = :b), 'open - 50 5001', 'DD05 B: open, $50 left, in dollars');
SELECT is((SELECT (r ->> 'status') || ' ' || COALESCE(r ->> 'days_late', '-') FROM jsonb_array_elements(:'every'::jsonb -> 'rows') r
            WHERE (r ->> 'id')::bigint = :d), 'paid -', 'DD05 D: paid, never overdue though its day passed');

-- ── DD06 each filter, each sort, both ways, and the pages ──
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'overdue', 'number', false, 0$$, :fresh))), :'na', 'DD06 Overdue: A only');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'open', 'number', false, 0$$, :fresh))), :'nb', 'DD06 Not paid: B only');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'paid', 'number', false, 0$$, :fresh))), concat_ws(',', :'ne', :'nc', :'nd'),
  'DD06 Paid: the empty one, C and D');
SELECT is((pg_temp.list(atk.staff(901, 5003), format($$%s, 'paid', 'number', false, 0$$, :fresh)) ->> 'total')::int, 3, 'DD06 Paid counts 3');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'total', true, 0$$, :fresh))), concat_ws(',', :'na', :'nb', :'nd', :'nc', :'ne'),
  'DD06 by total, largest first: the dollars count at their worth in dinars');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'left', true, 0$$, :fresh))), concat_ws(',', :'na', :'nb', :'nd', :'nc', :'ne'),
  'DD06 by what is left, then the newest');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'due', false, 0$$, :fresh))), concat_ws(',', :'na', :'nd', :'nb', :'nc', :'ne'),
  'DD06 by due day, earliest first, no day last');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'due', true, 0$$, :fresh))), concat_ws(',', :'nb', :'nd', :'na', :'nc', :'ne'),
  'DD06 by due day, latest first, no day still last');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'status', false, 0$$, :fresh))), concat_ws(',', :'na', :'nb', :'nd', :'nc', :'ne'),
  'DD06 by state: overdue, not paid, then paid');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'paid', true, 0$$, :fresh))), concat_ws(',', :'nd', :'nc', :'nb', :'ne', :'na'),
  'DD06 by paid, most first');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'date', true, 0$$, :fresh))), concat_ws(',', :'nd', :'nc', :'nb', :'ne', :'na'),
  'DD06 by date, newest first (made in the same second: the newest number first)');
SELECT is(pg_temp.nums(pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'number', false, 3$$, :fresh))), concat_ws(',', :'nc', :'nd'),
  'DD06 the next page starts after the rows the screen has');
SELECT is((pg_temp.list(atk.staff(901, 5003), format($$%s, 'all', 'number', false, 50$$, :fresh)) -> 'rows'), '[]'::jsonb, 'DD06 past the end: no rows');

-- ── DD07 who may read: the supplier money permissions only; the owner; never another business ──
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.list_supplier_invoices(%s, 'all', 'number', false, 0)$$, :fresh),
  'NO_PERMISSION', 'DD07 a waiter reads the invoices');
SELECT atk.refused(atk.cust(atk.c(1)), format($$SELECT public.list_supplier_invoices(%s, 'all', 'number', false, 0)$$, :fresh),
  'NO_PERMISSION', 'DD07 a customer reads the invoices');
SELECT atk.refused(atk.staff(901, 5004), format($$SELECT public.list_supplier_invoices(%s, 'all', 'number', false, 0)$$, :fresh),
  'STAFF_INACTIVE', 'DD07 a suspended login');
SELECT is((pg_temp.list(atk.owner(901), format($$%s, 'all', 'number', false, 0$$, :fresh)) ->> 'total')::int, 5, 'DD07 allowed: the owner');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.list_supplier_invoices(%s, 'all', 'number', false, 0)$$, :fresh),
  'NOT_FOUND', 'DD07 another business reads Fresh Farms');
SELECT is(pg_temp.list(atk.staff(902, 5003), $$5000, 'all', 'number', false, 0$$) -> 'counts' ->> 'all', '1',
  'DD07 902''s Al-Noor (supplier 5000) lists only 902''s own invoice 5000');
SELECT is(pg_temp.list(atk.staff(902, 5003), $$5000, 'all', 'number', false, 0$$) -> 'rows' -> 0 ->> 'due_date', NULL,
  'DD07 ... without the day 901 gave its own invoice 5000');

-- ── DD08 refused: bad inputs ──
SELECT atk.refused(atk.owner(901), format('SELECT public.list_supplier_invoices(%s)', x), 'INVALID_VALUE', 'DD08 list_supplier_invoices(' || x || ')')
  FROM unnest(ARRAY[format($$%s, 'late', 'number', false, 0$$, :fresh), format($$%s, NULL, 'number', false, 0$$, :fresh),
    format($$%s, 'all', 'price', false, 0$$, :fresh), format($$%s, 'all', 'number', NULL, 0$$, :fresh),
    format($$%s, 'all', 'number', false, -1$$, :fresh), format($$%s, 'all', 'number', false, 100001$$, :fresh),
    format($$%s, 'all', 'number', false, NULL$$, :fresh), format($$%s, 'all; DROP TABLE public.invoice', 'number', false, 0$$, :fresh)]) x;
SELECT atk.refused(atk.owner(901), $$SELECT public.list_supplier_invoices(987654321, 'all', 'number', false, 0)$$, 'NOT_FOUND', 'DD08 no such supplier');

-- ── DD09 a removed supplier: their invoices' day never changes again, and their page is gone ──
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.create_supplier(gen_random_uuid(), 'Old Dairy', NULL)$$) ->> 'id')::bigint AS old \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.create_invoice(gen_random_uuid(), %s, 5000)$$, :old)) ->> 'id_invoice')::bigint AS oi \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.update_supplier(%s, 'Old Dairy', NULL, true, true)$$, :old), 'DD09 setup: Old Dairy removed');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_invoice_due_date(%s, %L)$$, :oi, :'today'), 'SUPPLIER_REMOVED', 'DD09 a day on their invoice');
SELECT is(pg_temp.direct(format($$UPDATE public.invoice SET due_date = %L WHERE id_business = 901 AND id = %s$$, :'today', :oi)),
  'SUPPLIER_REMOVED', 'DD09 the same written straight into the table');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.list_supplier_invoices(%s, 'all', 'number', false, 0)$$, :old), 'NOT_FOUND', 'DD09 their page');

SELECT is(atk.drift(), '', 'DD01-DD09 every cache still matches its rows');
SELECT * FROM finish();
ROLLBACK;

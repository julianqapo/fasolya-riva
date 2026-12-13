-- sql_test/attack/100_bill_history.sql — Reservation history (0308, 0309, 0311): list_bill_history lists every closed bill of
-- the business (one only, by its number, for a customer's QR code), filtered (the day opened, paid or unpaid, the final total's range, a dish, a name), sorted, counted and paged
-- by the database; list_bill_guests (cloud) answers who joined with the app, by nickname, and the bills a nickname joined; a
-- hybrid shop PC asks through list_bill_guests_server. c1 sits at 901's bill 5000 (table 5, a cola of 1,500), c2 at 5001
-- (table 6, a cola); Ahmed is 901's business customer 5000.
-- Categories A (another business), C (permission), D (anonymous), F (bad values), M (modes), P (privacy).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.h(p_claims jsonb, p_args text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT atk.val(p_claims, 'SELECT public.list_bill_history(' || p_args || ')') $f$;
-- one bill's row, by its id (every bill of one test has the same opened_at: one transaction)
CREATE FUNCTION pg_temp.bill(p jsonb, p_id bigint) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT e FROM jsonb_array_elements(p -> 'rows') e WHERE (e ->> 'id')::bigint = p_id $f$;
-- the ids listed, in order
CREATE FUNCTION pg_temp.ids(p jsonb) RETURNS text LANGUAGE sql AS
  $f$ SELECT COALESCE(string_agg(e ->> 'id', ' ' ORDER BY n), '') FROM jsonb_array_elements(p -> 'rows') WITH ORDINALITY x(e, n) $f$;
-- the ids in order, biggest first or smallest first: bills opened in one transaction share opened_at, so the order falls back
-- to the id; b3's id comes from a sequence a rollback never resets (below 5000 on a fresh database, above it after a few runs)
CREATE FUNCTION pg_temp.by_id(p_ids bigint[], p_desc boolean) RETURNS text LANGUAGE sql AS
  $f$ SELECT string_agg(x::text, ' ' ORDER BY CASE WHEN p_desc THEN -x ELSE x END) FROM unnest(p_ids) x $f$;
\set every 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0'

-- ---------------------------------------------------------------- BH01: closed bills only (owner, 2026-12-13, 0311)
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), :'every')), '', 'BH01 the two open bills are not history yet (fails on 0308, which listed them)');
SELECT is((pg_temp.h(atk.owner(901), :'every') ->> 'total')::int, 0, 'BH01 counted: none');

-- ---------------------------------------------------------------- BH02: paid and unpaid
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash')$$, 'BH setup: table 5 pays cash');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'debt', p_id_business_customer => 5000)$$, 'BH setup: table 6 goes on Ahmed''s tab');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), :'every')), '5001 5000', 'BH02 closed, both are listed (closed in one transaction: the larger number first)');
SELECT is(pg_temp.bill(pg_temp.h(atk.owner(901), :'every'), 5000) - 'opened_at' - 'closed_at',
  jsonb_build_object('id', 5000, 'is_closed', true, 'order_type', 'on_site', 'place_number', 5, 'place_characters', NULL,
    'final_total', 1500.000, 'owed', 0, 'debtors', '[]'::jsonb), 'BH02 the cash bill: its table, its total, nothing owed');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''paid'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0')), '5000', 'BH02 paid: the bill paid in cash');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''unpaid'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0')), '5001', 'BH02 unpaid: the bill closed on a debt');
SELECT is(pg_temp.bill(pg_temp.h(atk.owner(901), :'every'), 5001) - 'opened_at' - 'closed_at',
  jsonb_build_object('id', 5001, 'is_closed', true, 'order_type', 'on_site', 'place_number', 6, 'place_characters', NULL,
    'final_total', 1500.000, 'owed', 1500.000, 'debtors', '["Ahmed"]'::jsonb), 'BH02 the debt bill: closed, Ahmed still owes it all');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1500, 5000, 'cash')$$, 'BH setup: Ahmed pays his debt');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''paid'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0')), '5001 5000', 'BH02 a debt paid off: the bill is paid');
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), 5000, 'on_site')$$) ->> 'id_reservation')::bigint AS b3 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product": 5001, "quantity": 2}]')$$, :b3), 'BH setup: two dishes on it');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''unpaid'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0')), '',
  'BH02 an open bill is never unpaid history (fails on 0308, which counted it unpaid)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$$, :b3,
  (SELECT final_total FROM public.reservation WHERE id_business = 901 AND id = :b3)), 'BH setup: it is paid in cash');

-- ---------------------------------------------------------------- BH03: the other filters, and sorting
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, 5001, NULL, NULL, ''date'', true, 0')), :b3::text, 'BH03 a dish: only the bill it was ordered on');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', 10000, NULL, NULL, NULL, NULL, ''date'', true, 0')), :b3::text, 'BH03 from 10,000');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, 1500, NULL, NULL, NULL, ''date'', true, 0')), '5001 5000', 'BH03 up to 1,500');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''total'', true, 0')), :b3 || ' 5001 5000', 'BH03 largest total first');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''where'', false, 0')), pg_temp.by_id(ARRAY[5000, :b3], false) || ' 5001', 'BH03 by table (the same table: the smaller number first)');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), format('%L, %L, %L, NULL, NULL, NULL, NULL, NULL, %L, true, 0', current_date + 3, current_date + 4, 'all', 'date'))), '',
  'BH03 days with no bill: none (days well after today: in the business''s time zone today may already be tomorrow)');
SELECT is((pg_temp.h(atk.owner(901), format('%L, %L, %L, NULL, NULL, NULL, NULL, NULL, %L, true, 0', current_date - 1, current_date + 1, 'all', 'date')) ->> 'total')::int, 3,
  'BH03 days around today: all three');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 2')), least(5000, :b3)::text, 'BH03 the next page starts after the rows the screen has');

-- ---------------------------------------------------------------- BH04: a name: on a debt, or an app guest's nickname
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, ''ahm'', NULL, ''date'', true, 0')), '5001', 'BH04 part of Ahmed''s name, any case');
SELECT is(atk.val(atk.owner(901), $$SELECT public.list_bill_guests('NICK_C1', NULL)$$) -> 'named', '[5000]'::jsonb, 'BH04 the bills c1 joined');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, ''nick_c1'', ARRAY[5000]::bigint[], ''date'', true, 0')), '5000',
  'BH04 handed back to the list, it finds c1''s bill');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, ARRAY[5000]::bigint[], ''date'', true, 0')), pg_temp.by_id(ARRAY[5000, 5001, :b3], true),
  'BH04 bills without a name filter nothing');
SELECT is(atk.val(atk.owner(901), $$SELECT public.list_bill_guests(NULL, ARRAY[5000, 5001, 424242]::bigint[])$$),
  '{"named": [], "guests": [{"id_reservation": 5000, "nicknames": ["nick_c1"]}, {"id_reservation": 5001, "nicknames": ["nick_c2"]}]}'::jsonb,
  'BH04 the guests of the bills shown, by nickname');

-- ---------------------------------------------------------------- BH05 (A, P): another business, and names behind permission
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(902), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, ARRAY[5000]::bigint[], ''date'', true, 0')), '',
  'BH05 (A) 902 sees none of 901''s closed bills (its own 5000 and 5001 are still open)');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(902), 'NULL, NULL, ''all'', NULL, NULL, NULL, ''ahm'', NULL, ''date'', true, 0')), '', 'BH05 (A) 902 finds no Ahmed of 901');
SELECT is(atk.val(atk.owner(902), $$SELECT public.list_bill_guests('nick_c1', ARRAY[5000]::bigint[])$$),
  '{"named": [], "guests": [{"id_reservation": 5000, "nicknames": ["nick_c3"]}]}'::jsonb, 'BH05 (A) 902 never sees 901''s guests, only its own');
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_staff_permission(5002, %s, true)', (SELECT id FROM public.access_list WHERE code = 'view_reports')),
  'BH setup: 5002 may view reports, nothing else');
SELECT is(pg_temp.bill(pg_temp.h(atk.staff(901, 5002), :'every'), 5001) -> 'debtors', '[]'::jsonb, 'BH05 (P) reports alone: no customer''s name (DEBT CUSTOMER READ RULE)');
SELECT is(pg_temp.ids(pg_temp.h(atk.staff(901, 5002), 'NULL, NULL, ''all'', NULL, NULL, NULL, ''ahm'', NULL, ''date'', true, 0')), '',
  'BH05 (P) nor finds a bill by it');
SELECT is(pg_temp.bill(pg_temp.h(atk.staff(901, 5003), :'every'), 5001) -> 'debtors', '["Ahmed"]'::jsonb, 'BH05 (P) staff who take payments see it');

-- ---------------------------------------------------------------- BH08 (A): one bill, by the number on a customer's QR code (0311)
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0, 5001')), '5001', 'BH08 only the bill scanned');
SELECT is((pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0, 5001') ->> 'total')::int, 1, 'BH08 counted: one');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(902), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0, 5001')), '',
  'BH08 (A) 902 scanning 901''s bill 5001 finds nothing (its own 5001 is open)');
SELECT is(pg_temp.ids(pg_temp.h(atk.owner(901), 'NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0, 424242')), '', 'BH08 a bill that does not exist: none');

-- ---------------------------------------------------------------- BH06 (C, D, F): refused
SELECT atk.refused(r, 'SELECT public.list_bill_history(' || :'every' || ')', c, 'BH06 refused: ' || d)
  FROM (VALUES (atk.staff(901, 5001), 'NO_PERMISSION', 'a waiter without reports'), (atk.staff(901, 5004), 'STAFF_INACTIVE', 'a suspended staff member'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'a visitor')) v(r, c, d);
SELECT atk.refused(r, $$SELECT public.list_bill_guests(NULL, NULL)$$, c, 'BH06 guests refused: ' || d)
  FROM (VALUES (atk.staff(901, 5001), 'NO_PERMISSION', 'a waiter without reports'), (atk.staff(901, 5004), 'STAFF_INACTIVE', 'a suspended staff member'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'a customer'), (atk.anon(), '42501', 'a visitor')) v(r, c, d);
SELECT atk.refused(atk.owner(901), 'SELECT public.list_bill_history(' || a || ')', 'INVALID_VALUE', 'BH06 bad values: ' || a)
  FROM (VALUES ('NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, ''date'', true, 0'), ('NULL, NULL, ''some'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0'),
               ('NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''profit'', true, 0'), ('NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', NULL, 0'),
               ('NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, -1'), ('NULL, NULL, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 100001'),
               ('current_date, current_date - 1, ''all'', NULL, NULL, NULL, NULL, NULL, ''date'', true, 0'),
               ('NULL, NULL, ''all'', -1, NULL, NULL, NULL, NULL, ''date'', true, 0'), ('NULL, NULL, ''all'', 10, 5, NULL, NULL, NULL, ''date'', true, 0'),
               ('NULL, NULL, ''all'', NULL, NULL, NULL, ''   '', NULL, ''date'', true, 0'),
               ('NULL, NULL, ''all'', NULL, NULL, NULL, repeat(''a'', 61), NULL, ''date'', true, 0'),
               ('NULL, NULL, ''all'', NULL, NULL, NULL, ''a'', array_fill(1::bigint, ARRAY[5001]), ''date'', true, 0')) v(a);
SELECT atk.refused(atk.owner(901), 'SELECT public.list_bill_guests(' || a || ')', 'INVALID_VALUE', 'BH06 guests, bad values: ' || a)
  FROM (VALUES ('''  '', NULL'), ('repeat(''a'', 61), NULL'), ('NULL, array_fill(1::bigint, ARRAY[51])')) v(a);

-- ---------------------------------------------------------------- BH07 (M): the shop PC asks for its tablets, only in hybrid
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_bill_guests_server(NULL, NULL)',
  'SYNC_NOT_HYBRID', 'BH07 a cloud business''s shop PC: its tablets ask the cloud themselves');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), $$SELECT public.list_bill_guests_server('nick_c2', ARRAY[5001]::bigint[])$$),
  '{"named": [5001], "guests": [{"id_reservation": 5001, "nicknames": ["nick_c2"]}]}'::jsonb, 'BH07 a hybrid shop PC gets its own business''s guests');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-0000000009ff'), 'SELECT public.list_bill_guests_server(NULL, NULL)',
  'SERVER_REPLACED', 'BH07 a replaced shop PC');
SELECT atk.refused(r, 'SELECT public.list_bill_guests_server(NULL, NULL)', 'NO_PERMISSION', 'BH07 not a shop PC: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'a customer')) v(r, d);
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_bill_guests_server(repeat(''a'', 61), NULL)',
  'INVALID_VALUE', 'BH07 a name too long');
SELECT is(to_regprocedure('public.fn_bill_guests(bigint,text,bigint[])') IS NOT NULL AND
          NOT has_function_privilege('authenticated', 'public.fn_bill_guests(bigint,text,bigint[])', 'EXECUTE'), true,
  'BH07 the core read is never granted: it takes the business as an input');

SELECT * FROM finish();
ROLLBACK;

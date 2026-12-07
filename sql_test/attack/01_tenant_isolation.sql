-- sql_test/attack/01_tenant_isolation.sql — category A: business isolation (BUSINESS ISOLATION RULE).
-- Attacker: staff 'all' (every permission) and the owner of the clinic 902. Victim: the restaurant 901.
-- The four businesses use the same ids; rows made below come from the shared sequences, so they exist in
-- 901 only. Every attack must answer NOT_FOUND (the same answer as "does not exist") and change nothing.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- rows that exist in 901 only, made by 901's owner through the real functions
SELECT atk.val(atk.owner(901), $$SELECT public.record_payment(gen_random_uuid(), 5001, 500, 5000, 'cash')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.record_damage(gen_random_uuid(), 5000, 1)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'Rent')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece', false)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_place(gen_random_uuid(), 77)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_booking(gen_random_uuid(), 5000, now() + interval '3 days', 2, 'Omar', NULL)$$);
SELECT atk.val(atk.owner(901), $$SELECT public.find_or_create_business_customer('Lina', '07733333333')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.add_staff('cook', 'Pass#1234')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.add_currency('EUR', 'E')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Bar","ar":"-","syr":"-","ku":"-"}')$$);
SELECT atk.val(atk.owner(901), $$SELECT public.add_shortcut_order('no onion')$$);
SELECT
  (SELECT max(x.id) FROM public.reservation_order x WHERE x.id_business = 901 AND x.id_reservation = 5000 AND NOT EXISTS (SELECT 1 FROM public.reservation_order y WHERE y.id_business = 902 AND y.id = x.id)) AS line,
  (SELECT max(x.id) FROM public.reservation_transaction x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction y WHERE y.id_business = 902 AND y.id = x.id)) AS txn,
  (SELECT max(x.id) FROM public.product_finish_movement x WHERE x.id_business = 901 AND x.type = 'damaged' AND NOT EXISTS (SELECT 1 FROM public.product_finish_movement y WHERE y.id_business = 902 AND y.id = x.id)) AS mov,
  (SELECT max(x.id) FROM public.invoice x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.invoice y WHERE y.id_business = 902 AND y.id = x.id)) AS inv,
  (SELECT max(x.id) FROM public.expenditure_type x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.expenditure_type y WHERE y.id_business = 902 AND y.id = x.id)) AS etype,
  (SELECT max(x.id) FROM public.product x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.product y WHERE y.id_business = 902 AND y.id = x.id)) AS prod,
  (SELECT max(x.id) FROM public.place x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.place y WHERE y.id_business = 902 AND y.id = x.id)) AS place,
  (SELECT max(x.id) FROM public.booking x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.booking y WHERE y.id_business = 902 AND y.id = x.id)) AS booking,
  (SELECT max(x.id) FROM public.business_customer x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.business_customer y WHERE y.id_business = 902 AND y.id = x.id)) AS bcust,
  (SELECT max(x.id) FROM public.staff x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.staff y WHERE y.id_business = 902 AND y.id = x.id)) AS staff,
  (SELECT max(x.id) FROM public.currency x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.currency y WHERE y.id_business = 902 AND y.id = x.id)) AS cur,
  (SELECT max(x.id) FROM public.menu x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.menu y WHERE y.id_business = 902 AND y.id = x.id)) AS menu,
  (SELECT max(x.id) FROM public.shortcut_order x WHERE x.id_business = 901 AND NOT EXISTS (SELECT 1 FROM public.shortcut_order y WHERE y.id_business = 902 AND y.id = x.id)) AS shortcut
\gset
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 902 AND id = :line), 0::bigint, 'A00 setup: 901''s new line id does not exist in 902');

-- A01: reading another business's rows, table by table (every table with id_business)
SELECT ok(atk.q(atk.staff(902, 5003), format('SELECT count(*) FROM public.%I WHERE id_business <> 902', c.relname)) IN ('0', '42501'),
          'A01 staff of 902 reads no row of another business in ' || c.relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname = 'public' AND c.relkind = 'r'
   AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'id_business' AND NOT a.attisdropped)
 ORDER BY c.relname;
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.reservation'), '2', 'A01 allowed: staff of 902 read their own two bills');
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.business'), '1', 'A01 business table: only their own business');
SELECT is(atk.q(atk.staff(903, 5003), 'SELECT count(*) FROM public.customer'), '0', 'A01 retailer staff read no customer (nobody joined or ordered there)');
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.join_table WHERE id_business = 901'), '0', 'A01 clinic staff read no join of the restaurant');
-- A07: a PostgREST embedded read is a join: still only own rows
SELECT is(atk.q(atk.staff(902, 5003), 'SELECT count(*) FROM public.reservation r JOIN public.reservation_order o ON o.id_reservation = r.id'),
          '2', 'A07 join of bills and lines across all ids returns only 902''s two lines');

-- A02: every kind of id from 901, sent by 902's strongest staff member or owner
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.cancel_order_line(%s, false)', :line), 'NOT_FOUND', 'A02 cancel another business''s line');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.set_line_done(%s, true)', :line), 'NOT_FOUND', 'A02 mark another business''s line done');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.cancel_transaction(%s)', :txn), 'NOT_FOUND', 'A02 cancel another business''s payment');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, NULL, NULL, NULL, 'x')$$, :txn), 'NOT_FOUND', 'A02 correct another business''s payment');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.cancel_movement(%s)', :mov), 'NOT_FOUND', 'A02 undo another business''s stock movement');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.record_invoice_payment(gen_random_uuid(), %s, 'payment', 100, 5000, 'cash')$$, :inv), 'NOT_FOUND', 'A02 pay another business''s supplier invoice');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.set_discount(NULL, %s, 'amount', 1)$$, :inv), 'NOT_FOUND', 'A02 discount another business''s invoice');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.receive_stock(gen_random_uuid(), 5000, 1, 100, 'purchase', %s)$$, :inv), 'NOT_FOUND', 'A02 receive stock on another business''s invoice');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, 100, 5000, 'cash')$$, :etype), 'NOT_FOUND', 'A02 spend on another business''s expense type');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.set_product_price(%s, 1)', :prod), 'NOT_FOUND', 'A02 reprice another business''s product');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":%s,"quantity":1}]'')', :prod), 'NOT_FOUND', 'A02 sell another business''s product on my bill');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.open_bill(gen_random_uuid(), %s, 'on_site')$$, :place), 'NOT_FOUND', 'A02 open a bill on another business''s table');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.cancel_booking(%s, 'cancelled')$$, :booking), 'NOT_FOUND', 'A02 cancel another business''s booking');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.update_business_customer(%s, 'x', NULL, NULL, true, false)$$, :bcust), 'NOT_FOUND', 'A02 edit another business''s customer');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5000, 'debt', p_id_business_customer => %s)$$, :bcust), 'NOT_FOUND', 'A02 put my bill''s debt on another business''s customer');
SELECT atk.refused(atk.owner(902), format($$SELECT public.update_staff(%s, 'cook', NULL, false, NULL)$$, :staff), 'NOT_FOUND', 'A02 owner suspends another business''s staff');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.set_staff_permission(%s, 3, true)', :staff), 'NOT_FOUND', 'A02 give a permission to another business''s staff');
SELECT atk.refused(atk.owner(902), format($$SELECT public.set_exchange_rate(%s, 1000, 'base_per_unit')$$, :cur), 'NOT_FOUND', 'A02 set a rate on another business''s currency');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.record_payment(gen_random_uuid(), 5000, 100, %s, 'cash')$$, :cur), 'NOT_FOUND', 'A02 pay my bill in another business''s currency');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.update_menu(%s, '{"en":"x","ar":"-","syr":"-","ku":"-"}', false)$$, :menu), 'NOT_FOUND', 'A02 rename another business''s menu');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.remove_shortcut_order(%s)', :shortcut), 'NOT_FOUND', 'A02 delete another business''s quick note');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.mark_booking_arrived(%s, 5000)', :booking), 'NOT_FOUND', 'A02 seat another business''s booking');

-- A03: the same id in both businesses: the action lands on the caller's own row only
SELECT (SELECT total FROM public.reservation WHERE id_business = 901 AND id = 5000) AS total_901 \gset
SELECT atk.allowed(atk.staff(902, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5001,"quantity":1}]'')', 'A03 allowed: 902 adds a dish to its own bill 5000');
SELECT is((SELECT total FROM public.reservation WHERE id_business = 901 AND id = 5000), :total_901::numeric, 'A03 901''s bill 5000 (same id) unchanged');
SELECT is((SELECT total FROM public.reservation WHERE id_business = 902 AND id = 5000), 16500::numeric, 'A03 902''s bill 5000 = cola + dish');

-- A04: forged claims: the business of one login with the staff id of another business's owner
SELECT atk.refused(jsonb_build_object('role', 'authenticated', 'sub', gen_random_uuid(), 'id_business', 901,
                   'id_staff', (SELECT id FROM public.staff WHERE id_business = 902 AND is_admin)),
                   $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'STAFF_INACTIVE', 'A04 business of 901 + owner id of 902 is not a login');

-- A08: a customer seated in the restaurant reaches nothing at the clinic
SELECT is(atk.q(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(902)'), NULL, 'A08 customer seated in 901 sees no bill at 902');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.list_people_here(902)', 'CHAT_UNAVAILABLE', 'A08 customer seated in 901 lists nobody at 902 (a clinic: no people list)');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.request_chat(902, %s)', atk.ctx('join_c3')), 'CHAT_UNAVAILABLE', 'A08 customer of 901 asks a clinic patient to chat');

-- A09: staff of 902 make an app customer of a join at 901
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.find_or_create_app_business_customer(%s)', atk.ctx('join_c1')), 'NOT_FOUND', 'A09 credit for a customer who joined another business');

-- request keys belong to one business: the same key in two businesses is two actions
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money('aaaaaaaa-0000-4000-8000-000000000001', 1000, 5000)$$, 'A10 key K in 901');
SELECT atk.allowed(atk.owner(902), $$SELECT public.record_add_take_money('aaaaaaaa-0000-4000-8000-000000000001', 2000, 5000)$$, 'A10 the same key K in 902 is its own action');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 902 AND id_currency = 5000), 2000::numeric, 'A10 902''s drawer got its own 2,000');

SELECT * FROM finish();
ROLLBACK;

-- sql_test/attack/109_insights.sql — the Insights page's five reads (0355) and its permission, advanced_reports (ADVANCED
-- REPORTS RULE). They show costs, profit, sales and supplier prices, so: only the owner and staff with advanced_reports read
-- them (C), never another business's rows, although 901 and 902 use the same ids (I), every bad value is refused with its
-- code (V), and a read changes nothing (E). fn_occasions, the calendar, is granted to no login.
-- Categories C (permission), I (isolation), V (values), E (writes nothing).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE TEMP TABLE reads (fn text, q text) ON COMMIT DROP;
INSERT INTO reads VALUES
  ('insight_forecast',   $$SELECT public.insight_forecast('name', false, 'en', 0)$$),
  ('insight_waste',      $$SELECT public.insight_waste(now() - interval '30 days', 'cost', true, 'en', 0)$$),
  ('insight_profit',     $$SELECT public.insight_profit(now() - interval '30 days', 'profit', true, 'en', 0)$$),
  ('insight_busy_hours', $$SELECT public.insight_busy_hours(now() - interval '30 days')$$),
  ('insight_suppliers',  $$SELECT public.insight_suppliers('all', 'name', false, 'en', 0)$$),
  ('insight_shopping_list', $$SELECT public.insight_shopping_list(30)$$);

-- IN01 who may read: the waiter, a staff member with no permission, view_reports alone, a suspended login, a customer and a
-- visitor are refused; the owner and advanced_reports read
SELECT atk.refused(atk.staff(901, 5001), q, 'NO_PERMISSION', 'IN01 the waiter reads ' || fn) FROM reads;
SELECT atk.refused(atk.staff(901, 5002), q, 'NO_PERMISSION', 'IN01 a staff member with no permission reads ' || fn) FROM reads;
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_staff_permission(5002, 22, true)', 'IN01 setup: 5002 gets view_reports only');
SELECT atk.refused(atk.staff(901, 5002), q, 'NO_PERMISSION', 'IN01 view_reports alone is not enough for ' || fn) FROM reads;
SELECT atk.refused(atk.staff(901, 5004), q, 'STAFF_INACTIVE', 'IN01 a suspended login reads ' || fn) FROM reads;
SELECT atk.refused(atk.cust(atk.c(1)), q, 'NO_PERMISSION', 'IN01 a customer reads ' || fn) FROM reads;
SELECT atk.refused(atk.anon(), q, '42501', 'IN01 a visitor reads ' || fn) FROM reads;
SELECT atk.allowed(atk.owner(901), q, 'IN01 allowed: the owner reads ' || fn) FROM reads;
SELECT atk.allowed(atk.staff(901, 5003), q, 'IN01 allowed: advanced_reports reads ' || fn) FROM reads;
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_staff_permission(5002, 23, true)', 'IN01 setup: 5002 gets advanced_reports');
SELECT atk.allowed(atk.staff(901, 5002), q, 'IN01 allowed: advanced_reports alone reads ' || fn) FROM reads;
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_staff_permission(5002, 23, false)', 'IN01 setup: taken away again');
SELECT atk.refused(atk.staff(901, 5002), q, 'NO_PERMISSION', 'IN01 taken away: refused again for ' || fn) FROM reads;
-- the calendar is an inner function: no login calls it
SELECT atk.refused(atk.owner(901), $$SELECT count(*) FROM public.fn_occasions('2026-01-01', '2026-12-31')$$, '42501', 'IN01 fn_occasions is granted to no login');

-- IN02 a read writes nothing (every table compared before and after)
SELECT atk.fp() AS fp0 \gset
SELECT count(atk.val(atk.owner(901), q)) AS read_all FROM reads \gset
SELECT is(atk.fp(), :'fp0', 'IN02 the five reads change no row of any table');

-- IN03 BUSINESS ISOLATION: 902 (same product, batch and supplier ids) buys cola far cheaper, throws some away and sells some;
-- nothing of it reaches 901's answers
CREATE TEMP TABLE before901 ON COMMIT DROP AS SELECT fn, atk.val(atk.owner(901), q) AS v FROM reads WHERE fn <> 'insight_busy_hours';
SELECT (atk.val(atk.owner(902), $$SELECT public.receive_stock(gen_random_uuid(), 5000, 100, 100, 5000)$$) ->> 'id_product_finish')::bigint AS b902 \gset
SELECT ok(:b902 > 0, 'IN03 setup: 902 buys 100 colas at 1 each');
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_damage(gen_random_uuid(), %s, 10)', :b902), 'IN03 setup: 902 breaks 10');
SELECT atk.allowed(atk.owner(902), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":20}]')$$,
  'IN03 setup: 902 sells 20');
SELECT is(atk.val(atk.owner(901), r.q), b.v, 'IN03 901''s ' || r.fn || ' is the same after 902''s day')
  FROM reads r JOIN before901 b ON b.fn = r.fn;
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(901), $$SELECT public.insight_suppliers('all', 'name', false, 'en', 0)$$) -> 'rows') x,
                 jsonb_array_elements(x -> 'offers') o WHERE (o ->> 'price')::numeric = 1), 0::bigint,
  'IN03 902''s price of 1 is never one of 901''s offers');
SELECT ok((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.owner(902), $$SELECT public.insight_waste(now() - interval '1 hour', 'cost', true, 'en', 0)$$) -> 'rows')) = 1,
  'IN03 902 sees its own waste');

-- IN04 bad values: each refused with INVALID_VALUE, nothing saved
SELECT atk.refused(atk.owner(901), x.q, 'INVALID_VALUE', 'IN04 ' || x.why)
  FROM (VALUES
    ($$SELECT public.insight_forecast(NULL, false, 'en', 0)$$, 'forecast: no sort'),
    ($$SELECT public.insight_forecast('cost', false, 'en', 0)$$, 'forecast: a sort it does not have'),
    ($$SELECT public.insight_forecast('name', NULL, 'en', 0)$$, 'forecast: no direction'),
    ($$SELECT public.insight_forecast('name', false, 'fr', 0)$$, 'forecast: an unknown language'),
    ($$SELECT public.insight_forecast('name', false, 'en', -1)$$, 'forecast: a negative offset'),
    ($$SELECT public.insight_forecast('name', false, 'en', 100001)$$, 'forecast: a huge offset'),
    ($$SELECT public.insight_forecast('name', false, 'en', NULL)$$, 'forecast: no offset'),
    ($$SELECT public.insight_waste(NULL, 'cost', true, 'en', 0)$$, 'waste: no start'),
    ($$SELECT public.insight_waste(now(), 'price', true, 'en', 0)$$, 'waste: a sort it does not have'),
    ($$SELECT public.insight_waste(now(), 'cost', true, NULL, 0)$$, 'waste: no language'),
    ($$SELECT public.insight_waste(now(), 'cost', true, 'en', -5)$$, 'waste: a negative offset'),
    ($$SELECT public.insight_profit(NULL, 'profit', true, 'en', 0)$$, 'profit: no start'),
    ($$SELECT public.insight_profit(now(), 'expiring', true, 'en', 0)$$, 'profit: another page''s sort'),
    ($$SELECT public.insight_profit(now(), 'profit', NULL, 'en', 0)$$, 'profit: no direction'),
    ($$SELECT public.insight_busy_hours(NULL)$$, 'busy hours: no start'),
    ($$SELECT public.insight_busy_hours('-infinity')$$, 'busy hours: since the beginning of time (counted day by day)'),
    ($$SELECT public.insight_busy_hours(now() - interval '11 years')$$, 'busy hours: more than 10 years'),
    ($$SELECT public.insight_busy_hours(now() + interval '1 hour')$$, 'busy hours: a start ahead of now'),
    ($$SELECT public.insight_suppliers(NULL, 'name', false, 'en', 0)$$, 'suppliers: no filter'),
    ($$SELECT public.insight_suppliers('cheapest', 'name', false, 'en', 0)$$, 'suppliers: a filter it does not have'),
    ($$SELECT public.insight_suppliers('all', 'profit', false, 'en', 0)$$, 'suppliers: another page''s sort'),
    ($$SELECT public.insight_suppliers('all', 'name', false, 'en', 100001)$$, 'suppliers: a huge offset'),
    ($$SELECT public.insight_shopping_list(NULL)$$, 'shopping list: no days'),
    ($$SELECT public.insight_shopping_list(14)$$, 'shopping list: days it does not offer'),
    ($$SELECT public.insight_shopping_list(-30)$$, 'shopping list: negative days')) x(q, why);
-- a period that has not begun yet is a valid question with an empty answer, never an error
SELECT is((atk.val(atk.owner(901), $$SELECT public.insight_waste('infinity', 'cost', true, 'en', 0)$$) ->> 'total')::bigint, 0::bigint,
  'IN04 waste since a time ahead: nothing');
SELECT is((atk.val(atk.owner(901), $$SELECT public.insight_profit('infinity', 'name', false, 'en', 0)$$) ->> 'total')::bigint, 0::bigint,
  'IN04 profit since a time ahead: nothing');
-- the permission itself: only the owner gives it (GRANT LIMIT RULE: a giver needs it first)
SELECT atk.refused(atk.staff(901, 5001), 'SELECT public.set_staff_permission(5001, 23, true)', 'NO_PERMISSION',
  'IN04 the waiter gives himself advanced_reports');

-- IN05 the count itself, fn_stock_forecast (0401), takes the business as an input, so no login may call it: another
-- business's stock and use would be one call away
SELECT atk.refused(c, $$SELECT * FROM public.fn_stock_forecast(902, 'UTC', current_date)$$, '42501', 'IN05 ' || who || ' calls the forecast''s count for 902')
  FROM (VALUES (atk.owner(901), 'the owner of 901'), (atk.staff(901, 5003), 'advanced_reports in 901'), (atk.owner(902), 'the owner of 902 himself'),
               (atk.cust(atk.c(1)), 'a customer'), (atk.anon(), 'a visitor')) x(c, who);

-- IN06 a read must not stop the shop (0401, INSIGHT FORECAST RULE point 5): a staff read holds the business lock, so while
-- the forecast counts, nobody in 901 sends an order or takes a payment. 300 products, received the normal way: the forecast
-- and the shopping list both answer within the 10 seconds one request may take (shop-pc/server/src/database/db.ts); the
-- limit is the database's own, so a slower answer is an error here as it is on the tablet. How the work grows is counted,
-- without a clock, in sql_test/65_insights.sql.
SELECT atk.allowed(atk.owner(901), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)', 'IN06 setup: a paper for 300 products');
SELECT max(id) AS inv300 FROM public.invoice WHERE id_business = 901 \gset
SELECT is((SELECT count(*) FROM generate_series(1, 300, 50) k, LATERAL (SELECT atk.val(atk.owner(901), format(
    $$SELECT public.receive_stock_lines(gen_random_uuid(), %s, (SELECT jsonb_agg(jsonb_build_object('name',
        jsonb_build_object('en', 'Shelf ' || i, 'ar', 'رف ' || i, 'syr', '-', 'ku', '-'), 'id_menu', 5000, 'unit', 'piece', 'quantity', 5,
        'total', 100, 'expiry', current_date + 5 + i %% 30)) FROM generate_series(%s, %s) i))$$, :inv300, k, k + 49)) AS v) x WHERE x.v IS NOT NULL),
  6::bigint, 'IN06 setup: 300 products received');
SET LOCAL statement_timeout = '10s';
SELECT is((atk.val(atk.owner(901), $$SELECT public.insight_forecast('buy_week', true, 'en', 0)$$) ->> 'total')::bigint >= 300, true,
  'IN06 the forecast of 300 products answers within 10 seconds');
SELECT is(atk.val(atk.owner(901), 'SELECT public.insight_shopping_list(30)') ->> 'days', '30',
  'IN06 their shopping list too');
SET LOCAL statement_timeout = 0;

SELECT * FROM finish();
ROLLBACK;

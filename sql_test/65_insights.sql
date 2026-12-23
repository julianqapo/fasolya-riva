-- sql_test/65_insights.sql — the Insights page's five reads (0355), as Riva's owner, on rows made the way a real business
-- makes them: suppliers, invoices, stock received, dishes sold on a bill, damage and a write-off, all through the real
-- functions. Only the clock is moved: a year of sales cannot be made in one test, so the sold rows are made now and their
-- created_at is then moved back to the day each stands for (the line's note names it). Everything is undone at the end
-- (ROLLBACK), so no later test sees these rows or the moved times.
-- Every expectation that depends on the calendar (which days are an occasion) is worked out from fn_occasions here, so the
-- file passes on any day of the year.
BEGIN;
SELECT test.login(1, (SELECT id FROM public.staff WHERE id_business = 1 AND is_admin));
SET ROLE authenticated;

-- fn_occasions: the days of each occasion (the Islamic ones from the tabular calendar, Easter from the Gregorian rule)
RESET ROLE;
SELECT test.eq((SELECT string_agg(name || ' ' || starts || '..' || ends, ', ' ORDER BY starts, name)
                  FROM public.fn_occasions('2026-01-01', '2026-12-31')),
  'new_year 2025-12-31..2026-01-01, ramadan 2026-02-18..2026-03-19, eid_al_fitr 2026-03-20..2026-03-22, nowruz 2026-03-20..2026-03-22, easter 2026-04-03..2026-04-06, eid_al_adha 2026-05-27..2026-05-30, christmas 2026-12-24..2026-12-26, new_year 2026-12-31..2027-01-01',
  'fn_occasions: the occasions of 2026');
SELECT test.eq((SELECT starts FROM public.fn_occasions('2027-01-01', '2027-12-31') WHERE name = 'ramadan'), '2027-02-08'::date,
  'Ramadan 2027 starts 10 days earlier in the year than 2026 (it moves)');
SELECT test.eq((SELECT starts FROM public.fn_occasions('2025-01-01', '2025-12-31') WHERE name = 'easter'), '2025-04-18'::date,
  'Easter 2025: Good Friday 18 April');
SELECT test.eq((SELECT count(*) FROM public.fn_occasions('2026-06-01', '2026-11-30')), 0::bigint, 'no occasion between June and November 2026');
SET ROLE authenticated;

-- the business's day, as the forecast counts it
SELECT (now() AT TIME ZONE timezone)::date AS today, timezone AS tz FROM public.business WHERE id = 1 \gset

-- every occasion day around today, read once by the test itself (fn_occasions is granted to no login)
RESET ROLE;
CREATE TEMP TABLE occd AS SELECT DISTINCT d::date AS day FROM public.fn_occasions(:'today'::date - 440, :'today'::date + 40) o,
  generate_series(o.starts, o.ends, interval '1 day') d;
SELECT count(*) AS coming FROM public.fn_occasions(:'today'::date, :'today'::date + 29) \gset
GRANT SELECT ON occd TO authenticated;
SET ROLE authenticated;

-- two suppliers; four stock products
SELECT (public.create_supplier(gen_random_uuid(), 'Baghdad Drinks') ->> 'id')::bigint AS sup_b \gset
SELECT test.bought(1000, '{"en":"Flat Pepsi","ar":"بيبسي","syr":"-","ku":"-"}', 'piece') AS p1 \gset
SELECT test.bought(1000, '{"en":"Feast Juice","ar":"عصير","syr":"-","ku":"-"}', 'piece') AS p3 \gset
SELECT test.bought(1000, '{"en":"Two Supplier Water","ar":"ماء","syr":"-","ku":"-"}', 'piece') AS p4 \gset
SELECT test.bought(1000, '{"en":"New Tea","ar":"شاي","syr":"-","ku":"-"}', 'piece') AS p5 \gset
SELECT public.set_product_price(:p1, 1000), public.set_product_price(:p3, 1000), public.set_product_price(:p5, 1000);

-- stock: P1 4,250 at 450 each and P3 9,000 at 450 each from Al-Noor (supplier 1000), P5 50 just bought
SELECT (public.create_invoice(gen_random_uuid(), 1000, 1000) ->> 'id_invoice')::bigint AS inv_a \gset
SELECT (public.receive_stock(gen_random_uuid(), :p1, 4250, 4250 * 450, :inv_a) ->> 'id_product_finish')::bigint AS b1 \gset
SELECT (public.receive_stock(gen_random_uuid(), :p3, 9000, 9000 * 450, :inv_a) ->> 'id_product_finish')::bigint AS b3 \gset
SELECT (public.receive_stock(gen_random_uuid(), :p5, 50, 50 * 450, :inv_a) ->> 'id_product_finish')::bigint AS b5 \gset

-- 420 days of sales on table 5's bill: P1 10 a day; P3 10 a day and 30 on every occasion day (a feast triples it)
SELECT (public.open_bill(gen_random_uuid(), 1000, 'on_site') ->> 'id_reservation')::bigint AS bill \gset
SELECT count(public.send_order(gen_random_uuid(), :bill, jsonb_build_array(
         jsonb_build_object('id_product', :p1, 'quantity', 10, 'note', 'd' || i))))
  FROM generate_series(1, 420) i;
SELECT count(public.send_order(gen_random_uuid(), :bill, jsonb_build_array(
         jsonb_build_object('id_product', :p3, 'quantity',
           CASE WHEN EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date - i) THEN 30 ELSE 10 END,
           'note', 'd' || i))))
  FROM generate_series(1, 420) i;
-- P5: 5 a day, only the last 3 days (too new for a forecast)
SELECT count(public.send_order(gen_random_uuid(), :bill, jsonb_build_array(jsonb_build_object('id_product', :p5, 'quantity', 5, 'note', 'd' || i))))
  FROM generate_series(1, 3) i;

-- P1: a batch of 100 expiring the day after tomorrow; the 4,250 have 50 left. Bought on the same old paper (STOCK FROM AN
-- INVOICE RULE, 0371: no batch is made here), so P1 is still last bought over a year ago
SELECT (public.receive_stock(gen_random_uuid(), :p1, 100, 100 * 450, :inv_a, :'today'::date + 2) ->> 'id_product_finish')::bigint AS b1x \gset

-- the clock: each line, its movements and the batches go back to their day (noon in the business's time zone)
RESET ROLE;
ALTER TABLE public.reservation_order DISABLE TRIGGER USER;
ALTER TABLE public.product_finish_movement DISABLE TRIGGER USER;
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.reservation_order o SET created_at = ((:'today'::date - substr(o.note, 2)::int) + time '12:00') AT TIME ZONE :'tz'
 WHERE o.id_business = 1 AND o.id_reservation = :bill AND o.note ~ '^d[0-9]+$';
UPDATE public.product_finish_movement m SET created_at = o.created_at
  FROM public.reservation_order o
 WHERE m.id_business = 1 AND o.id_business = 1 AND o.id = m.id_reservation_order AND o.id_reservation = :bill AND o.note ~ '^d[0-9]+$';
UPDATE public.product_finish SET created_at = now() - interval '425 days' WHERE id_business = 1 AND id IN (:b1, :b3, :b1x);
UPDATE public.product_finish SET created_at = now() - interval '4 days' WHERE id_business = 1 AND id = :b5;
ALTER TABLE public.reservation_order ENABLE TRIGGER USER;
ALTER TABLE public.product_finish_movement ENABLE TRIGGER USER;
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
SET ROLE authenticated;


-- the forecast rows of these products
CREATE TEMP TABLE fc AS SELECT r FROM jsonb_array_elements(
  (public.insight_forecast('name', false, 'en', 0) -> 'rows') || (public.insight_forecast('name', false, 'en', 50) -> 'rows')
  || (public.insight_forecast('name', false, 'en', 100) -> 'rows')) r;
SELECT r AS f1 FROM fc WHERE (r ->> 'id')::bigint = :p1 \gset
SELECT r AS f3 FROM fc WHERE (r ->> 'id')::bigint = :p3 \gset
SELECT r AS f5 FROM fc WHERE (r ->> 'id')::bigint = :p5 \gset

-- P1, the same every day for 420 days: every factor from last year is 1, whatever occasions come
SELECT test.eq(:'f1'::jsonb ->> 'confidence', 'good', 'P1 a year and more of history: a good forecast');
SELECT test.eq((:'f1'::jsonb ->> 'daily')::numeric, 10.0, 'P1 the usual day: 10');
SELECT test.eq((:'f1'::jsonb ->> 'week')::numeric, 70.0, 'P1 next 7 days: 70');
SELECT test.eq((:'f1'::jsonb ->> 'month')::numeric, 300.0, 'P1 next 30 days: 300');
SELECT test.eq((:'f1'::jsonb ->> 'left')::numeric, 150.0, 'P1 left: 50 + the 100 expiring');
-- FEFO: the 100 expiring first are used first; by the end of the day after tomorrow 30 are used, 70 thrown away
SELECT test.eq((:'f1'::jsonb ->> 'expiring')::numeric, 70.0, 'P1 70 of the expiring batch will not be used in time');
SELECT test.eq(:'f1'::jsonb ->> 'next_expiry', (:'today'::date + 2)::text, 'P1 its next expiry');
SELECT test.eq((:'f1'::jsonb ->> 'buy_week')::numeric, 0.0, 'P1 the 80 that will be used cover the next 7 days');
SELECT test.eq((:'f1'::jsonb ->> 'buy_month')::numeric, 220.0, 'P1 buy 300 − 80 for the next 30 days (the expiring 70 do not count)');
SELECT test.eq((:'f1'::jsonb ->> 'days_left')::int, 15, 'P1 the 150 last 15 days at 10 a day');

-- P3, triple on occasion days: each coming occasion day is forecast at 30, each usual day at 10. The usual day is the last
-- 28 days without their occasion days (all 28 when fewer than 7 are left, as in the last days of Ramadan)
SELECT CASE WHEN (SELECT count(*) FROM generate_series(1, 28) i
                   WHERE NOT EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date - i)) >= 7 THEN 10
            ELSE (SELECT avg(CASE WHEN EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date - i) THEN 30 ELSE 10 END)
                    FROM generate_series(1, 28) i) END AS base3 \gset
SELECT round(:base3 * sum(CASE WHEN EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date + n - 1) THEN 3 ELSE 1 END)
         FILTER (WHERE n <= 7), 1) AS week3,
       round(:base3 * sum(CASE WHEN EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date + n - 1) THEN 3 ELSE 1 END), 1) AS month3
  FROM generate_series(1, 30) n \gset
SELECT test.eq((:'f3'::jsonb ->> 'week')::numeric, :week3::numeric, 'P3 next 7 days: each occasion day from last year''s same occasion');
SELECT test.eq((:'f3'::jsonb ->> 'month')::numeric, :month3::numeric, 'P3 next 30 days: the same');
SELECT test.eq((:'f3'::jsonb ->> 'expiring')::numeric, 0.0, 'P3 no batch expires');

-- P5, three days of history: no forecast, and nothing to buy or throw away is said
SELECT test.eq(:'f5'::jsonb ->> 'confidence', 'none', 'P5 three days of history: no forecast');
SELECT test.eq((:'f5'::jsonb -> 'week') = 'null'::jsonb AND (:'f5'::jsonb -> 'buy_week') = 'null'::jsonb
               AND (:'f5'::jsonb -> 'expiring') = 'null'::jsonb, true, 'P5 no week, nothing to buy, nothing expiring');

-- the occasions of the next 30 days are the calendar's
SELECT test.eq(jsonb_array_length(public.insight_forecast('name', false, 'en', 0) -> 'occasions')::bigint,
  :coming::bigint, 'the coming occasions are listed');
-- sorted and paged by the database
SELECT test.eq((SELECT bool_and(a >= b) FROM (SELECT (r ->> 'buy_month')::numeric a, lead((r ->> 'buy_month')::numeric) OVER (ORDER BY o) b
                  FROM jsonb_array_elements(public.insight_forecast('buy_month', true, 'en', 0) -> 'rows') WITH ORDINALITY x(r, o)) t WHERE b IS NOT NULL),
  true, 'sorted by what to buy, largest first');
SELECT test.eq(public.insight_forecast('name', false, 'en', 1) -> 'rows' -> 0, public.insight_forecast('name', false, 'en', 0) -> 'rows' -> 1,
  'the second page starts where the first ended');
SELECT test.eq((public.insight_forecast('name', false, 'en', 0) ->> 'total')::bigint,
  (SELECT count(*) FROM public.product WHERE id_business = 1 AND NOT is_prepared AND NOT is_deleted), 'every stock product, no dish made to order');
SELECT test.expect_error($$SELECT public.insight_forecast('price', false, 'en', 0)$$, 'INVALID_VALUE');

-- waste: P3 2 broken; 3 written off, then undone (the reversal counts on its own day, so the period nets to 0)
SELECT public.record_damage(gen_random_uuid(), :b3, 2);
SELECT (public.record_write_off(gen_random_uuid(), :b3, 3) ->> 'id')::bigint AS wo \gset
SELECT public.cancel_movement(:wo);
SELECT r AS w3 FROM jsonb_array_elements(public.insight_waste(now() - interval '1 hour', 'cost', true, 'en', 0) -> 'rows') r
 WHERE (r ->> 'id')::bigint = :p3 \gset
SELECT test.eq((:'w3'::jsonb ->> 'damaged')::numeric, 2::numeric, 'waste: 2 broken');
SELECT test.eq((:'w3'::jsonb ->> 'expired')::numeric, 0::numeric, 'waste: the write-off undone in the period nets to 0');
SELECT test.eq((:'w3'::jsonb ->> 'cost')::numeric, 900::numeric, 'waste: 2 × 450');
SELECT test.eq((public.insight_waste(now() - interval '1 hour', 'cost', true, 'en', 0) ->> 'cost')::numeric, 900::numeric,
  'waste: the hour''s whole waste');
SELECT test.eq((public.insight_waste(now() + interval '1 hour', 'cost', true, 'en', 0) ->> 'total')::bigint, 0::bigint, 'waste: nothing after now');
SELECT test.expect_error($$SELECT public.insight_waste(NULL, 'cost', true, 'en', 0)$$, 'INVALID_VALUE');

-- profit: P3 sold 840 + 20 × occasion days in the 420 days; in the last 7 days, 10 or 30 a day at 1,000, bought at 450
SELECT sum(CASE WHEN EXISTS (SELECT 1 FROM occd WHERE occd.day = :'today'::date - i) THEN 30 ELSE 10 END) AS q7
  FROM generate_series(1, 7) i \gset
SELECT r AS pr3 FROM jsonb_array_elements(public.insight_profit(((:'today'::date - 7)::timestamp AT TIME ZONE :'tz'), 'profit', true, 'en', 0) -> 'rows') r
 WHERE (r ->> 'id')::bigint = :p3 \gset
SELECT test.eq((:'pr3'::jsonb ->> 'quantity')::numeric, :q7::numeric, 'profit: P3 units of the last 7 days');
SELECT test.eq((:'pr3'::jsonb ->> 'sales')::numeric, :q7 * 1000::numeric, 'profit: at 1,000 each');
SELECT test.eq((:'pr3'::jsonb ->> 'profit')::numeric, :q7 * 550::numeric, 'profit: 1,000 − 450 each');
SELECT test.eq((:'pr3'::jsonb ->> 'margin')::numeric, 0.55, 'profit: a margin of 55%');
-- a line taken off the bill is not a sale
SELECT (public.send_order(gen_random_uuid(), :bill, jsonb_build_array(jsonb_build_object('id_product', :p3, 'quantity', 1))) -> 'id_reservation_order' ->> 0)::bigint AS l9 \gset
SELECT public.cancel_order_line(:l9, false, gen_random_uuid());
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(public.insight_profit(now() - interval '1 hour', 'name', false, 'en', 0) -> 'rows') r
                 WHERE (r ->> 'id')::bigint = :p3), 0::bigint, 'profit: a cancelled line is not a sale');
SELECT test.expect_error($$SELECT public.insight_profit(now(), 'cost', true, 'en', 0)$$, 'INVALID_VALUE');

-- busy hours: the week's bills, by weekday and hour; each weekday once in 7 days
SELECT test.eq((SELECT sum(v::int) FROM jsonb_each_text(public.insight_busy_hours(now() - interval '6 days') -> 'weekdays') x(k, v)), 7::bigint,
  'busy hours: 7 days counted');
SELECT test.eq((SELECT bool_and(v::int = 1) FROM jsonb_each_text(public.insight_busy_hours(now() - interval '6 days') -> 'weekdays') x(k, v)), true,
  'busy hours: each weekday once');
SELECT test.eq((SELECT (c ->> 'bills')::int >= 1 FROM jsonb_array_elements(public.insight_busy_hours(now() - interval '6 days') -> 'cells') c
                 WHERE (c ->> 'weekday')::int = extract(isodow FROM now() AT TIME ZONE :'tz')
                   AND (c ->> 'hour')::int = extract(hour FROM (SELECT created_at FROM public.reservation WHERE id_business = 1 AND id = :bill) AT TIME ZONE :'tz')),
  true, 'busy hours: table 5''s bill is in the hour it was opened');
SELECT test.expect_error($$SELECT public.insight_busy_hours('-infinity')$$, 'INVALID_VALUE');
SELECT test.expect_error($$SELECT public.insight_busy_hours(now() + interval '1 day')$$, 'INVALID_VALUE');

-- suppliers: P4 from Al-Noor at 450, then Baghdad Drinks at 420, then Al-Noor again at 500 (a silent rise)
SELECT (public.create_invoice(gen_random_uuid(), :sup_b, 1000) ->> 'id_invoice')::bigint AS inv_b \gset
SELECT (public.receive_stock(gen_random_uuid(), :p4, 200, 200 * 450, :inv_a) ->> 'id_product_finish')::bigint AS b4a \gset
SELECT (public.receive_stock(gen_random_uuid(), :p4, 200, 200 * 420, :inv_b) ->> 'id_product_finish')::bigint AS b4b \gset
SELECT (public.receive_stock(gen_random_uuid(), :p4, 400, 400 * 500, :inv_a) ->> 'id_product_finish')::bigint AS b4c \gset
RESET ROLE;
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish SET created_at = now() - interval '60 days' WHERE id_business = 1 AND id = :b4a;
UPDATE public.product_finish SET created_at = now() - interval '50 days' WHERE id_business = 1 AND id = :b4b;
UPDATE public.product_finish SET created_at = now() - interval '10 days' WHERE id_business = 1 AND id = :b4c;
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
SET ROLE authenticated;
SELECT r AS s4 FROM jsonb_array_elements((public.insight_suppliers('all', 'name', false, 'en', 0) -> 'rows') || (public.insight_suppliers('all', 'name', false, 'en', 50) -> 'rows')) r WHERE (r ->> 'id')::bigint = :p4 \gset
SELECT test.eq((:'s4'::jsonb -> 'last' ->> 'id_supplier')::bigint, 1000::bigint, 'suppliers: bought last from Al-Noor');
SELECT test.eq((:'s4'::jsonb -> 'last' ->> 'price')::numeric, 500::numeric, '... at 500 a unit');
SELECT test.eq((:'s4'::jsonb -> 'cheapest' ->> 'id_supplier')::bigint, :sup_b::bigint, 'suppliers: Baghdad Drinks is the cheapest');
SELECT test.eq((:'s4'::jsonb -> 'cheapest' ->> 'price')::numeric, 420::numeric, '... at 420');
SELECT test.eq((:'s4'::jsonb ->> 'saving')::numeric, 80::numeric, 'suppliers: 80 less a unit');
SELECT test.eq((:'s4'::jsonb ->> 'saving_month')::numeric, 32000::numeric, 'suppliers: the 400 bought in the last 30 days, 32,000 less');
SELECT test.eq((:'s4'::jsonb -> 'rise' ->> 'id_supplier')::bigint, 1000::bigint, 'suppliers: Al-Noor raised the price');
SELECT test.eq((:'s4'::jsonb -> 'rise' ->> 'before')::numeric, 450::numeric, '... from 450');
SELECT test.eq((:'s4'::jsonb -> 'rise' ->> 'percent')::numeric, 0.1111, '... by 11%');
SELECT test.eq((SELECT string_agg(((o ->> 'price')::numeric)::int::text, ',') FROM jsonb_array_elements(:'s4'::jsonb -> 'offers') o), '420,500',
  'suppliers: every supplier''s latest price, cheapest first');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(public.insight_suppliers('cheaper', 'saving', true, 'en', 0) -> 'rows') r
                 WHERE (r ->> 'id')::bigint = :p4), 1::bigint, 'suppliers: P4 is under "cheaper elsewhere"');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(public.insight_suppliers('raised', 'rise', true, 'en', 0) -> 'rows') r
                 WHERE (r ->> 'id')::bigint = :p4), 1::bigint, 'suppliers: and under "price raised"');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements((public.insight_suppliers('all', 'name', false, 'en', 0) -> 'rows') || (public.insight_suppliers('all', 'name', false, 'en', 50) -> 'rows')) r
                 WHERE (r ->> 'id')::bigint IN (:p1, :p3)), 0::bigint, 'suppliers: a product last bought over a year ago is not compared');
-- the shopping list: P1 bought again, 10 from Baghdad Drinks at 420; for 30 days it needs 300 − (160 − 70 expiring) = 210
SELECT public.receive_stock(gen_random_uuid(), :p1, 10, 10 * 420, :inv_b);
SELECT public.insight_shopping_list(30) AS shop \gset
SELECT test.eq((SELECT (x ->> 'quantity')::numeric FROM jsonb_array_elements(:'shop'::jsonb -> 'suppliers') s, jsonb_array_elements(s -> 'lines') x
                 WHERE (s ->> 'id_supplier')::bigint = :sup_b AND (x ->> 'id')::bigint = :p1), 210::numeric,
  'shopping list: 210 of P1 from Baghdad Drinks, its cheapest supplier');
SELECT test.eq((SELECT (x ->> 'total')::numeric FROM jsonb_array_elements(:'shop'::jsonb -> 'suppliers') s, jsonb_array_elements(s -> 'lines') x
                 WHERE (x ->> 'id')::bigint = :p1), 88200::numeric, 'shopping list: 210 × 420');
SELECT test.eq((:'shop'::jsonb ->> 'total')::numeric, (SELECT sum((s ->> 'total')::numeric) FROM jsonb_array_elements(:'shop'::jsonb -> 'suppliers') s),
  'shopping list: the total is the suppliers'' totals');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(:'shop'::jsonb -> 'unassigned') x WHERE (x ->> 'id')::bigint IN (:p4, :p5)), 0::bigint,
  'shopping list: nothing without a forecast');
SELECT test.eq((SELECT count(*) FROM jsonb_array_elements(public.insight_shopping_list(7) -> 'suppliers') s, jsonb_array_elements(s -> 'lines') x
                 WHERE (x ->> 'id')::bigint = :p1), 0::bigint, 'shopping list: for 7 days P1 has enough');
SELECT test.expect_error($$SELECT public.insight_shopping_list(14)$$, 'INVALID_VALUE');
-- a supplier no longer used is never the one to buy from
SELECT public.update_supplier(:sup_b, 'Baghdad Drinks', NULL, false, false);
SELECT r AS s4b FROM jsonb_array_elements((public.insight_suppliers('all', 'name', false, 'en', 0) -> 'rows') || (public.insight_suppliers('all', 'name', false, 'en', 50) -> 'rows')) r WHERE (r ->> 'id')::bigint = :p4 \gset
SELECT test.eq((:'s4b'::jsonb -> 'cheapest' ->> 'id_supplier')::bigint, 1000::bigint, 'suppliers: an inactive supplier is never the cheapest to buy from');
SELECT test.eq((:'s4b'::jsonb ->> 'saving')::numeric, 0::numeric, '... so nothing is saved');
SELECT test.expect_error($$SELECT public.insight_suppliers('best', 'name', false, 'en', 0)$$, 'INVALID_VALUE');

-- FORECAST SPEED (0401, INSIGHT FORECAST RULE point 5): the forecast's work grows in step with the products, never with their
-- square. Counted in rows read, never in seconds, so it is the same on any computer: the function's own query is run with
-- EXPLAIN ANALYZE, and every row each step read or threw away is added up. Counted on the first day of the next Ramadan, the
-- day with the most occasion days ahead (30), so the test is as strict in July as in December.
-- 40 products, then 120 more, each with a batch that expires: what one product adds must not grow with how many there are.
RESET ROLE;
SELECT min(starts) AS feast FROM public.fn_occasions(:'today'::date, :'today'::date + 400) WHERE name = 'ramadan' AND starts >= :'today'::date \gset
CREATE FUNCTION pg_temp.forecast_work(p_day date) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE v_sql text; v_plan json;
BEGIN
  SELECT replace(replace(replace(p.prosrc, 'p_id_business', '1'), 'p_timezone', quote_literal(b.timezone)), 'p_today', format('%L::date', p_day))
    INTO v_sql FROM pg_proc p, public.business b WHERE p.oid = 'public.fn_stock_forecast(bigint, text, date)'::regprocedure AND b.id = 1;
  EXECUTE 'EXPLAIN (ANALYZE, TIMING OFF, COSTS OFF, FORMAT JSON) ' || v_sql INTO v_plan;
  RETURN (SELECT sum(((n ->> 'Actual Rows')::numeric + COALESCE((n ->> 'Rows Removed by Filter')::numeric, 0)
                      + COALESCE((n ->> 'Rows Removed by Join Filter')::numeric, 0)) * (n ->> 'Actual Loops')::numeric)
            FROM jsonb_path_query(v_plan::jsonb, 'strict $.** ? (@.type() == "object")') n WHERE n ? 'Actual Loops');
END $$;
CREATE FUNCTION pg_temp.more_products(p_from int, p_to int, p_expiry date) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(public.receive_stock_lines(gen_random_uuid(), 1000, (SELECT jsonb_agg(jsonb_build_object('name',
           jsonb_build_object('en', 'Speed ' || i, 'ar', 'سرعة ' || i, 'syr', '-', 'ku', '-'), 'id_menu', 1000, 'unit', 'piece',
           'quantity', 20, 'total', 9000, 'expiry', p_expiry + i % 20)) FROM generate_series(k, least(k + 19, p_to)) i)))
    FROM generate_series(p_from, p_to, 20) k $$;
GRANT EXECUTE ON FUNCTION pg_temp.more_products(int, int, date) TO authenticated;
SELECT pg_temp.forecast_work(:'feast') AS work_before \gset
SET ROLE authenticated;
SELECT pg_temp.more_products(1, 40, :'feast'::date + 5);
RESET ROLE;
SELECT pg_temp.forecast_work(:'feast') AS work_40 \gset
SET ROLE authenticated;
SELECT pg_temp.more_products(41, 160, :'feast'::date + 5);
RESET ROLE;
SELECT pg_temp.forecast_work(:'feast') AS work_160 \gset
SELECT test.eq((:work_160 - :work_40) / 120 <= 1.5 * (:work_40 - :work_before) / 40, true,
  format('forecast speed: one more product adds %s rows of work at first and %s once there are 160',
         round((:work_40 - :work_before) / 40), round((:work_160 - :work_40) / 120)));
SET ROLE authenticated;

-- the shopping list holds every product to buy, past the forecast's first page of 50 (0401: read once, not page by page):
-- 60 of those products sold 2 a day for the last 8 days with 20 bought, so each needs more within 30 days
SELECT (public.open_bill(gen_random_uuid(), NULL, 'takeaway') ->> 'id_reservation')::bigint AS bill2 \gset
SELECT count(public.set_product_price(p.id, 1000)) FROM (SELECT id FROM public.product WHERE id_business = 1 AND name ->> 'en' LIKE 'Speed %'
  ORDER BY id LIMIT 60) p;
SELECT count(public.send_order(gen_random_uuid(), :bill2, (SELECT jsonb_agg(jsonb_build_object('id_product', p.id, 'quantity', 2, 'note', 'd' || i))
         FROM (SELECT id FROM public.product WHERE id_business = 1 AND name ->> 'en' LIKE 'Speed %' ORDER BY id LIMIT 60) p)))
  FROM generate_series(1, 8) i;
RESET ROLE;
ALTER TABLE public.product_finish_movement DISABLE TRIGGER USER;
ALTER TABLE public.product_finish DISABLE TRIGGER USER;
UPDATE public.product_finish_movement m SET created_at = ((:'today'::date - substr(o.note, 2)::int) + time '12:00') AT TIME ZONE :'tz'
  FROM public.reservation_order o
 WHERE m.id_business = 1 AND o.id_business = 1 AND o.id = m.id_reservation_order AND o.id_reservation = :bill2;
UPDATE public.product_finish f SET created_at = now() - interval '9 days'
  FROM public.product p WHERE f.id_business = 1 AND p.id_business = 1 AND p.id = f.id_product AND p.name ->> 'en' LIKE 'Speed %';
ALTER TABLE public.product_finish_movement ENABLE TRIGGER USER;
ALTER TABLE public.product_finish ENABLE TRIGGER USER;
SET ROLE authenticated;
SELECT test.eq((SELECT count(*) FROM jsonb_path_query(public.insight_shopping_list(30), '$.suppliers[*].lines[*]') x
                 WHERE x -> 'name' ->> 'en' LIKE 'Speed %'), 60::bigint, 'shopping list: all 60 products to buy, past the first 50');
SELECT test.eq((SELECT bool_and((x ->> 'quantity')::numeric = ceil((f ->> 'buy_month')::numeric))
                  FROM jsonb_path_query(public.insight_shopping_list(30), '$.suppliers[*].lines[*]') x
                  JOIN (SELECT r FROM generate_series(0, 200, 50) o, jsonb_array_elements(public.insight_forecast('name', false, 'en', o) -> 'rows') r) y(f)
                    ON (f ->> 'id')::bigint = (x ->> 'id')::bigint WHERE x -> 'name' ->> 'en' LIKE 'Speed %'), true,
  'shopping list: the forecast''s own quantities, whole pieces');

-- the permission: a waiter without advanced_reports reads none of the five
SELECT test.login(1, 1000);
SELECT test.expect_error($$SELECT public.insight_forecast('name', false, 'en', 0)$$, 'NO_PERMISSION');
SELECT test.expect_error($$SELECT public.insight_suppliers('all', 'name', false, 'en', 0)$$, 'NO_PERMISSION');
RESET ROLE;
ROLLBACK;

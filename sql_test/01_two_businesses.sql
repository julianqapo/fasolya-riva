-- sql_test/01_two_businesses.sql — test data: two businesses whose rows use THE SAME ids (1000, 1001, …),
-- as a cloud database holding many local servers' rows does (BUSINESS ISOLATION RULE; CLAUDE.md, Build
-- order step 1). Inserted as the database owner, with every trigger running. Ids from 1000 up, so they
-- never meet the sequences the functions use.
--   Business 1 "riva" and business 2 "adam": base IQD (id 1000), USD (1001) at 1 USD = 1,310 IQD.
--   Staff 1000 in each: a waiter. Riva's waiter may take orders and payments; Adam's only take orders.
--   Menu 1000; cola 1000 (finished, 1,500), burger 1001 (made in the kitchen, 15,000, cost 5,000).
--   Supplier 1000, invoice 1000 with cola batches 1000 (7 at 750, no expiry) and 1001 (3 at 800, expires
--   tomorrow, so FEFO sells it first). Table 5 (place 1000).
DO $$
DECLARE b bigint; v_type public.sync_type := CASE current_setting('app.origin') WHEN 'local' THEN 'hybrid' ELSE 'cloud' END;
BEGIN
  FOREACH b IN ARRAY ARRAY[1, 2] LOOP
    INSERT INTO public.business (id, organization_slug, email, name, id_business_type, timezone, sync_type)
    VALUES (b, CASE b WHEN 1 THEN 'riva' ELSE 'adam' END, b || '@test.io', 'Business ' || b, 1, 'Asia/Baghdad', v_type);
    -- SUBSCRIPTION RULE (0114): on the cloud a business needs paid time to add bills, products, suppliers, invoices and
    -- bookings; give it its free month, as register_business does (the table exists only on the cloud)
    IF pg_catalog.to_regclass('public.business_subscription') IS NOT NULL THEN
      EXECUTE 'INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, starts_at, expire_at)
               SELECT $1, id, 0, currency_code, now(), now() FROM public.subscription_plan WHERE is_default' USING b;
    END IF;
    INSERT INTO public.currency (id, id_business, code, symbol, is_base) VALUES (1000, b, 'IQD', 'IQD', true);
    INSERT INTO public.currency (id, id_business, code, symbol) VALUES (1001, b, 'USD', '$');
    INSERT INTO public.exchange_rate (id_business, id_currency_from, id_currency_to, rate) VALUES (b, 1001, 1000, 1310);
    INSERT INTO public.staff (id, id_business, username, password_hash) VALUES (1000, b, 'waiter', 'x');
    INSERT INTO public.access_permission (id_business, id_staff, id_access_list)
      SELECT b, 1000, id FROM public.access_list WHERE code IN ('take_orders', 'cancel_order_line', 'corrections')   -- corrections: a bill's discount (0262)
         OR (b = 1 AND code IN ('take_payment', 'cancel_payment'));
    INSERT INTO public.menu (id, id_business, name) VALUES (1000, b, '{"en":"Kitchen","ar":"المطبخ","syr":"-","ku":"-"}');
    INSERT INTO public.product (id, id_business, id_menu, name, unit, is_prepared) VALUES
      (1000, b, 1000, '{"en":"Cola","ar":"كولا","syr":"-","ku":"-"}', 'piece', false),
      (1001, b, 1000, '{"en":"Burger","ar":"برغر","syr":"-","ku":"-"}', 'portion', true);
    INSERT INTO public.product_price (id_business, id_product, price) VALUES (b, 1000, 1500), (b, 1001, 15000);
    INSERT INTO public.product_prep (id_business, id_product, cost) VALUES (b, 1001, 5000);
    INSERT INTO public.supplier (id, id_business, name) VALUES (1000, b, 'Al-Noor');
    INSERT INTO public.invoice (id, id_business, id_supplier, id_currency, exchange_rate, inv_num) VALUES (1000, b, 1000, 1000, 1, 0);
    INSERT INTO public.product_finish (id, id_business, id_product, source, id_invoice, quantity, item_left, cost, cost_base, expiry_date) VALUES
      (1000, b, 1000, 'purchase', 1000, 7, 0, 750, 0, NULL),
      (1001, b, 1000, 'purchase', 1000, 3, 0, 800, 0, current_date + 1);
    INSERT INTO public.place (id, id_business, number) VALUES (1000, b, 5);
  END LOOP;
END $$;
SELECT test.eq((SELECT count(*) FROM public.staff WHERE is_admin), 2::bigint, 'one owner row per business');
SELECT test.eq((SELECT item_left FROM public.product WHERE id_business = 1 AND id = 1000), 10.000, 'cola stock in business 1');
-- the two businesses were given fixed ids; move the counter past them, as a real server's counter would be
SELECT setval(pg_get_serial_sequence('public.business', 'id'), 100);

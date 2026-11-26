-- scripts/dev-new-order.sql — one more made-up app order for "Riva Test Restaurant" on the DEVELOPMENT database only,
-- sent by the test customer Lina through checkout_order with her login simulated (as scripts/dev-seed.sql does), so the
-- Online orders page can be watched receiving an order live. Run scripts/dev-seed.sql first.
--
-- Run (dev only):  psql "$FASOLYA_DEV_DB_URL" -f scripts/dev-new-order.sql
\set ON_ERROR_STOP on
BEGIN;
CREATE FUNCTION pg_temp.as_login(p_claims jsonb, p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', p_claims::text, true);
  SET LOCAL ROLE authenticated;
  EXECUTE p_sql INTO r;
  RESET ROLE;
  RETURN r;
END $$;

DO $$
DECLARE
  v_b bigint := (SELECT id FROM public.business WHERE organization_slug = 'riva-test');
  v_cust uuid := (SELECT id FROM public.customer WHERE email = 'lina@customer.test');
  v_contact bigint := (SELECT max(id) FROM public.customer_contact WHERE id_customer = v_cust);
  v_loc bigint := (SELECT max(id) FROM public.customer_location WHERE id_customer = v_cust);
  v_kebab bigint := (SELECT id FROM public.product WHERE id_business = v_b AND name ->> 'en' = 'Kebab');
  v_tea bigint := (SELECT id FROM public.product WHERE id_business = v_b AND name ->> 'en' = 'Tea');
BEGIN
  IF v_b IS NULL OR v_cust IS NULL THEN RAISE EXCEPTION 'Run scripts/dev-seed.sql first'; END IF;
  PERFORM pg_temp.as_login(jsonb_build_object('sub', v_cust, 'role', 'authenticated', 'email', 'lina@customer.test'),
    format('SELECT public.checkout_order(gen_random_uuid(), %s, %L, %L, %s, %s)', v_b,
      jsonb_build_array(jsonb_build_object('id_product', v_kebab, 'quantity', 2), jsonb_build_object('id_product', v_tea, 'quantity', 2)),
      'delivery', v_contact, v_loc));
  RAISE NOTICE 'A new order from Lina is waiting';
END $$;
COMMIT;

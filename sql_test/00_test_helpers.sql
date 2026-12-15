-- sql_test/00_test_helpers.sql — helpers for the test files (test schema only; never in a migration).
-- Part of: database tests (CLAUDE.md, Build order step 1).
--   test.login(business, staff)   act as that staff member's login (JWT claims), then SET ROLE authenticated
--   test.customer(uuid)           act as a customer login
--   test.expect_error(sql, code)  the SQL must fail with that DETAIL code (or SQLSTATE); deferred checks
--                                 are forced inside, so a closed-bill imbalance is caught here too
--   test.eq(actual, expected, label)  fail unless equal
CREATE SCHEMA test;
GRANT USAGE ON SCHEMA test TO PUBLIC;

CREATE FUNCTION test.login(p_id_business bigint, p_id_staff bigint) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('id_business', p_id_business, 'id_staff', p_id_staff,
         'sub', gen_random_uuid(), 'iat', floor(extract(epoch FROM now())), 'exp', floor(extract(epoch FROM now())) + 8 * 3600)::text, false);
$$;
-- the owner's own Supabase login with an email code entered just now (OWNER REAUTH RULE, EMAIL CODE LOGIN RULE)
CREATE FUNCTION test.owner_email_login(p_id_business bigint) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('id_business', p_id_business,
         'id_staff', (SELECT id FROM public.staff WHERE id_business = p_id_business AND is_admin), 'sub', gen_random_uuid(),
         'email', (SELECT email FROM public.business WHERE id = p_id_business),
         'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch FROM now()))))::text, false);
$$;
CREATE FUNCTION test.customer(p_id uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p_id, 'email', p_id || '@test.io')::text, false);
$$;
CREATE FUNCTION test.expect_error(p_sql text, p_code text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_detail text; v_state text; v_msg text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    SET CONSTRAINTS ALL IMMEDIATE;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    SET CONSTRAINTS ALL DEFERRED;
    IF v_state = p_code OR (v_detail LIKE '{%' AND v_detail::jsonb ->> 'code' = p_code) THEN
      RAISE NOTICE 'ok  refused (%): %', p_code, left(regexp_replace(p_sql, '\s+', ' ', 'g'), 90);
      RETURN;
    END IF;
    RAISE EXCEPTION 'FAIL expected % but got % % (%): %', p_code, v_state, v_detail, v_msg, p_sql;
  END;
  RAISE EXCEPTION 'FAIL expected % but it succeeded: %', p_code, p_sql;
END $$;
CREATE FUNCTION test.eq(p_actual anycompatible, p_expected anycompatible, p_label text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_actual IS DISTINCT FROM p_expected THEN
    RAISE EXCEPTION 'FAIL %: expected %, got %', p_label, p_expected, p_actual;
  END IF;
  RAISE NOTICE 'ok  %: %', p_label, p_actual;
END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA test TO PUBLIC;

-- A bought product, made the one way a business makes it (MENU MAKES PREPARED RULE, 0357): on a supplier's paper
-- (receive_stock_lines on invoice 1000 of the login's business), its first batch then removed (delete_unused_batch), so it
-- has no stock. Runs as the login the test set (test.login); returns the product.
CREATE FUNCTION test.bought(p_id_menu bigint, p_name jsonb, p_unit text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v jsonb;
BEGIN
  v := public.receive_stock_lines(gen_random_uuid(), 1000, jsonb_build_array(jsonb_build_object('name', p_name, 'id_menu', p_id_menu,
         'unit', p_unit, 'quantity', 1, 'total', 0)));
  PERFORM public.delete_unused_batch((v -> 'batches' -> 0 ->> 'id_product_finish')::bigint);
  RETURN (v -> 'batches' -> 0 ->> 'id_product')::bigint;
END $$;
GRANT EXECUTE ON FUNCTION test.bought(bigint, jsonb, text) TO PUBLIC;

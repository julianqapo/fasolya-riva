-- 0357_menu_makes_prepared
--
-- RUNS ON: both
-- WHAT:    create_product no longer takes p_is_prepared: every product the Menu page adds is made by the business
--          (is_prepared = true). A bought product comes in only on a supplier's paper (receive_stock_lines,
--          create_invoice_with_stock), which makes it with its first stock.
-- WHY:     owner, 2026-12-15: "from the menu we only add products that are prepared"; the input is removed by the
--          owner's name (Database rules 1, the exceptions; scripts/release/inputs-removed.json), so going back one
--          version leaves that version's Add product refused until the shop updates again.
-- SAFE:    replaces one function; no table or row changes; products already made keep their kind.
-- MATCHES: sql/rpc/create_product.sql
-- TESTS:   sql_test/attack/113_menu_makes_prepared.sql, and every test that made a bought product now makes it on a paper

DROP FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean);

CREATE FUNCTION public.create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_product', pg_catalog.jsonb_build_object('m', p_id_menu, 'n', p_name, 'u', p_unit));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF p_unit IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a unit', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted FOR SHARE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (l.o_id_business, p_id_menu, p_name, p_unit, true)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name, 'unit', p_unit, 'is_prepared', true), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit) TO authenticated;

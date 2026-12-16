-- create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit) RETURNS jsonb   [K]
--
-- RUNS ON:   both
-- PURPOSE:   Adds a product made by the business (a dish, a room night, a visit): always is_prepared (MENU MAKES PREPARED
--            RULE, owner 2026-12-15, 0357). It is sold only once it has a price and a cost. A product bought to sell or to cook
--            with comes in on a supplier's paper (fn_receive_lines), with its first stock.
--            Why: the Menu page only makes what the business prepares; asking "made in the kitchen?" there was a choice
--            with one right answer. Example: a burger added with the switch left on "bought" has no stock, so the Bill
--            would refuse every burger. (Replaced 0357: p_is_prepared chose the kind; removed by the owner's name, so the input is gone.)
-- INPUTS:    p_request_key; its menu section; its name in en, ar, syr, ku; its unit (not chosen: piece; UNIT RULE, 2026-12-16)
-- OUTPUT:    {"id": the row}
-- TABLES:    menu (read), product (insert), log
-- LOCKS:     business lock and staff row, request_key; the section FOR SHARE (a section removed at the same second waits,
--            then refuses with SECTION_NOT_EMPTY)
-- CHECKS:    permission 'manage_menu'; an active menu section of this business (NOT_FOUND); a name of exactly the four languages, each text of at most 120 characters (INVALID_VALUE, fn_name_valid, 0193); a unit (INVALID_VALUE),
--            the name filled in at least one (NAME_REQUIRED, 0123). trg_product_menu_guard holds both in the table too.
-- CALLED BY: menu page (Add product)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, NOT_FOUND, INVALID_VALUE, NAME_REQUIRED, REQUEST_KEY_*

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
  -- UNIT RULE (owner, 2026-12-16): no unit chosen means piece; portion, tray, gram and millilitre
  -- are gone (a portion is a piece, a tray is counted as a piece, weight is kilo, liquid is litre),
  -- so they are refused here too
  p_unit := COALESCE(p_unit, 'piece');
  IF p_unit IN ('portion', 'tray', 'g', 'ml') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the unit is piece, kilo or litre', NULL, NULL);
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

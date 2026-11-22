-- 0017_settings_functions
--
-- RUNS ON: both
-- WHAT:    The settings functions: products, prices and prep costs, menu sections and their printers,
--          quick notes, places, suppliers, expense types, currencies and exchange rates (owner only),
--          the business's customer list, staff (owner only) and permissions (GRANT LIMIT RULE), each
--          staff member's theme, the owner's POS login, and product photos.
-- WHY:     MISSING FUNCTION RULE: every screen that changes a table does it through a function with its
--          permission and Log row; no login writes a table (RPC ONLY RULE).
-- MATCHES: sql/rpc/<name>.sql for each function below.

-- rpc/create_product.sql
CREATE FUNCTION public.create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_product', pg_catalog.jsonb_build_object('m', p_id_menu, 'n', p_name, 'u', p_unit, 'p', p_is_prepared));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  IF p_unit IS NULL OR p_is_prepared IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a unit and whether it is made in the kitchen', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared) VALUES (l.o_id_business, p_id_menu, p_name, p_unit, p_is_prepared)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name, 'unit', p_unit, 'is_prepared', p_is_prepared), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_product(uuid, bigint, jsonb, public.product_unit, boolean) TO authenticated;

-- rpc/update_product.sql
CREATE FUNCTION public.update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.product p WHERE p.id_business = l.o_id_business AND p.id = p_id_product FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed product is not brought back; add a new one', 'product', p_id_product);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  UPDATE public.product SET id_menu = p_id_menu, name = p_name, unit = COALESCE(p_unit, unit), is_prepared = COALESCE(p_is_prepared, is_prepared),
         is_active = COALESCE(p_is_active, is_active), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_product;
  v_id := p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_product(bigint, bigint, jsonb, public.product_unit, boolean, boolean, boolean) TO authenticated;

-- rpc/set_product_price.sql
CREATE FUNCTION public.set_product_price(p_id_product bigint, p_price bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_price IS NULL OR p_price < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a price is 0 or more', 'product', p_id_product); END IF;
  PERFORM 1 FROM public.product_price WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_price (id_business, id_product, price, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_product, p_price, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_product) DO UPDATE SET price = EXCLUDED.price, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_price', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'price', p_price), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_price(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_price(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_price(bigint, bigint) TO authenticated;

-- rpc/set_product_prep_cost.sql
CREATE FUNCTION public.set_product_prep_cost(p_id_product bigint, p_cost bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product AND is_prepared;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('prepared product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF p_cost IS NULL OR p_cost < 0 THEN PERFORM public.fn_raise('NEGATIVE_VALUE', 'a cost is 0 or more', 'product', p_id_product); END IF;
  PERFORM 1 FROM public.product_prep WHERE id_business = l.o_id_business AND id_product = p_id_product FOR UPDATE;
  INSERT INTO public.product_prep (id_business, id_product, cost) VALUES (l.o_id_business, p_id_product, p_cost)
  ON CONFLICT (id_business, id_product) DO UPDATE SET cost = EXCLUDED.cost RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_prep', v_id, 'update', pg_catalog.jsonb_build_object('id_product', p_id_product, 'cost', p_cost), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_product_prep_cost(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_prep_cost(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_prep_cost(bigint, bigint) TO authenticated;

-- rpc/create_menu.sql
CREATE FUNCTION public.create_menu(p_request_key uuid, p_name jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_menu', pg_catalog.jsonb_build_object('n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  INSERT INTO public.menu (id_business, name) VALUES (l.o_id_business, p_name) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_menu(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_menu(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_menu(uuid, jsonb) TO authenticated;

-- rpc/update_menu.sql
CREATE FUNCTION public.update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF p_name IS NULL OR NOT (p_name ?& ARRAY['en', 'ar', 'syr', 'ku']) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the name needs en, ar, syr and ku', NULL, NULL);
  END IF;
  UPDATE public.menu SET name = p_name, is_deleted = COALESCE(p_is_deleted, is_deleted) OR is_deleted,
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) OR is_deleted THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_menu RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'update', pg_catalog.jsonb_build_object('name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_menu(bigint, jsonb, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_menu(bigint, jsonb, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_menu(bigint, jsonb, boolean) TO authenticated;

-- rpc/set_menu_printer.sql
CREATE FUNCTION public.set_menu_printer(p_id_menu bigint, p_printer_name text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');

  IF pg_catalog.btrim(COALESCE(p_printer_name, '')) = '' THEN PERFORM public.fn_raise('INVALID_VALUE', 'choose a printer', NULL, NULL); END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  INSERT INTO public.menu_printer (id_business, id_menu, printer_name) VALUES (l.o_id_business, p_id_menu, p_printer_name)
  ON CONFLICT (id_business, id_menu, printer_name) DO UPDATE SET printer_name = EXCLUDED.printer_name RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'insert', pg_catalog.jsonb_build_object('id_menu', p_id_menu, 'printer_name', p_printer_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_menu_printer(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_menu_printer(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_menu_printer(bigint, text) TO authenticated;

-- rpc/remove_menu_printer.sql
CREATE FUNCTION public.remove_menu_printer(p_id_menu_printer bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_printers');

  DELETE FROM public.menu_printer WHERE id_business = l.o_id_business AND id = p_id_menu_printer RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'printer mapping not found', 'menu_printer', p_id_menu_printer); END IF;
  PERFORM public.fn_log(l.o_id_business, 'menu_printer', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.remove_menu_printer(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_menu_printer(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_menu_printer(bigint) TO authenticated;

-- rpc/add_shortcut_order.sql
CREATE FUNCTION public.add_shortcut_order(p_shortcut text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_shortcut, ''))) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a note is 1 to 100 characters', NULL, NULL);
  END IF;
  INSERT INTO public.shortcut_order (id_business, shortcut) VALUES (l.o_id_business, pg_catalog.btrim(p_shortcut))
  ON CONFLICT (id_business, shortcut) DO UPDATE SET shortcut = EXCLUDED.shortcut RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'shortcut_order', v_id, 'insert', pg_catalog.jsonb_build_object('shortcut', p_shortcut), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_shortcut_order(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_shortcut_order(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_shortcut_order(text) TO authenticated;

-- rpc/remove_shortcut_order.sql
CREATE FUNCTION public.remove_shortcut_order(p_id_shortcut_order bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  DELETE FROM public.shortcut_order WHERE id_business = l.o_id_business AND id = p_id_shortcut_order RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'note not found', 'shortcut_order', p_id_shortcut_order); END IF;
  PERFORM public.fn_log(l.o_id_business, 'shortcut_order', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.remove_shortcut_order(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.remove_shortcut_order(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.remove_shortcut_order(bigint) TO authenticated;

-- rpc/create_place.sql
CREATE FUNCTION public.create_place(p_request_key uuid, p_number integer, p_characters text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_places');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_place', pg_catalog.jsonb_build_object('n', p_number, 'c', p_characters));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF p_number IS NULL OR p_number <= 0 OR pg_catalog.char_length(COALESCE(p_characters, '')) > 10 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a number above 0 and a label of at most 10 characters', NULL, NULL);
  END IF;
  INSERT INTO public.place (id_business, number, characters) VALUES (l.o_id_business, p_number, NULLIF(p_characters, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'place', v_id, 'insert', pg_catalog.jsonb_build_object('number', p_number, 'characters', p_characters), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_place(uuid, integer, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_place(uuid, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_place(uuid, integer, text) TO authenticated;

-- rpc/update_place.sql
CREATE FUNCTION public.update_place(p_id_place bigint, p_number integer, p_characters text, p_status public.place_status, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_places');

  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.place p WHERE p.id_business = l.o_id_business AND p.id = p_id_place FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('place %s not found', p_id_place), 'place', p_id_place); END IF;
  IF p_number IS NULL OR p_number <= 0 OR pg_catalog.char_length(COALESCE(p_characters, '')) > 10 OR p_status IS NULL
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the number, label and status; a removed place is not brought back', 'place', p_id_place);
  END IF;
  IF (p_status = 'not_available' OR COALESCE(p_is_deleted, false))
     AND EXISTS (SELECT 1 FROM public.reservation WHERE id_business = l.o_id_business AND id_place = p_id_place AND NOT is_discharged) THEN
    PERFORM public.fn_raise('PLACE_TAKEN', 'close or move the open bill on this place first', 'place', p_id_place);
  END IF;
  UPDATE public.place SET number = p_number, characters = NULLIF(p_characters, ''), status = p_status,
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_place;
  v_id := p_id_place;
  PERFORM public.fn_log(l.o_id_business, 'place', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'status', p_status, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_place(bigint, integer, text, public.place_status, boolean) TO authenticated;

-- rpc/create_supplier.sql
CREATE FUNCTION public.create_supplier(p_request_key uuid, p_name text, p_email text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_supplier', pg_catalog.jsonb_build_object('n', p_name, 'e', p_email));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND email = p_email AND NOT is_deleted) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', NULL);
  END IF;
  INSERT INTO public.supplier (id_business, name, email) VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(p_email, '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_supplier(uuid, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_supplier(uuid, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_supplier(uuid, text, text) TO authenticated;

-- rpc/update_supplier.sql
CREATE FUNCTION public.update_supplier(p_id_supplier bigint, p_name text, p_email text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');

  SELECT pg_catalog.to_jsonb(s) INTO v_old FROM public.supplier s WHERE s.id_business = l.o_id_business AND s.id = p_id_supplier FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true)) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters; a removed supplier is not brought back', 'supplier', p_id_supplier);
  END IF;
  IF p_email IS NOT NULL AND EXISTS (SELECT 1 FROM public.supplier WHERE id_business = l.o_id_business AND email = p_email
       AND NOT is_deleted AND id <> p_id_supplier) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another supplier has this email', 'supplier', p_id_supplier);
  END IF;
  UPDATE public.supplier SET name = pg_catalog.btrim(p_name), email = NULLIF(p_email, ''), is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted),
         is_deleted = COALESCE(p_is_deleted, is_deleted), deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_supplier;
  v_id := p_id_supplier;
  PERFORM public.fn_log(l.o_id_business, 'supplier', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_supplier(bigint, text, text, boolean, boolean) TO authenticated;

-- rpc/create_expenditure_type.sql
CREATE FUNCTION public.create_expenditure_type(p_request_key uuid, p_name text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_expenditure_type', pg_catalog.jsonb_build_object('n', p_name));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR EXISTS (SELECT 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND name = pg_catalog.btrim(p_name) AND NOT is_deleted) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new name of 1 to 200 characters', NULL, NULL);
  END IF;
  INSERT INTO public.expenditure_type (id_business, name) VALUES (l.o_id_business, pg_catalog.btrim(p_name)) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'expenditure_type', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_expenditure_type(uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_expenditure_type(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_expenditure_type(uuid, text) TO authenticated;

-- rpc/update_expenditure_type.sql
CREATE FUNCTION public.update_expenditure_type(p_id_expenditure_type bigint, p_name text, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('expenses');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR EXISTS (SELECT 1 FROM public.expenditure_type WHERE id_business = l.o_id_business AND name = pg_catalog.btrim(p_name)
                  AND NOT is_deleted AND id <> p_id_expenditure_type) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name of 1 to 200 characters, not used by another type', NULL, NULL);
  END IF;
  UPDATE public.expenditure_type SET name = pg_catalog.btrim(p_name), is_deleted = COALESCE(p_is_deleted, is_deleted) OR is_deleted,
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) OR is_deleted THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_expenditure_type RETURNING id INTO v_id;
  IF v_id IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'expense type not found', 'expenditure_type', p_id_expenditure_type); END IF;
  PERFORM public.fn_log(l.o_id_business, 'expenditure_type', v_id, 'update', pg_catalog.jsonb_build_object('name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_expenditure_type(bigint, text, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_expenditure_type(bigint, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_expenditure_type(bigint, text, boolean) TO authenticated;

-- rpc/add_currency.sql
CREATE FUNCTION public.add_currency(p_code text, p_symbol text, p_decimal_places integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = '' OR p_decimal_places NOT BETWEEN 0 AND 4
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new 3-letter code, a symbol and 0 to 4 decimal places', 'currency', NULL);
  END IF;
  INSERT INTO public.currency (id_business, code, symbol, decimal_places) VALUES (l.o_id_business, p_code, p_symbol, p_decimal_places)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'insert', pg_catalog.jsonb_build_object('code', p_code, 'decimal_places', p_decimal_places), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_currency(text, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_currency(text, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_currency(text, text, integer) TO authenticated;

-- rpc/update_currency.sql
CREATE FUNCTION public.update_currency(p_id_currency bigint, p_code text, p_symbol text, p_decimal_places integer, p_is_active boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.currency c WHERE c.id_business = l.o_id_business AND c.id = p_id_currency FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency); END IF;
  IF COALESCE(p_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_symbol, '')) = '' OR p_decimal_places NOT BETWEEN 0 AND 4
     OR ((v_old ->> 'is_base')::boolean AND NOT COALESCE(p_is_active, true))
     OR EXISTS (SELECT 1 FROM public.currency WHERE id_business = l.o_id_business AND code = p_code AND id <> p_id_currency) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the code, symbol and decimals; the base currency is always offered', 'currency', p_id_currency);
  END IF;
  UPDATE public.currency SET code = p_code, symbol = p_symbol, decimal_places = p_decimal_places, is_active = COALESCE(p_is_active, is_active)
   WHERE id_business = l.o_id_business AND id = p_id_currency;
  v_id := p_id_currency;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'code', p_code, 'decimal_places', p_decimal_places), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_currency(bigint, text, text, integer, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_currency(bigint, text, text, integer, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_currency(bigint, text, text, integer, boolean) TO authenticated;

-- rpc/delete_currency.sql
CREATE FUNCTION public.delete_currency(p_id_currency bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency); END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.invoice_transaction WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.expenditure WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.add_take_money WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.invoice WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.monthly_business_summary_snapshot WHERE id_business = l.o_id_business AND id_currency = p_id_currency)
  OR EXISTS (SELECT 1 FROM public.exchange_rate WHERE id_business = l.o_id_business AND p_id_currency IN (id_currency_from, id_currency_to)) THEN
    PERFORM public.fn_raise('CURRENCY_IN_USE', 'this currency is used; stop offering it instead', 'currency', p_id_currency);
  END IF;
  DELETE FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency;
  v_id := p_id_currency;
  PERFORM public.fn_log(l.o_id_business, 'currency', v_id, 'delete', '{}'::jsonb, l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.delete_currency(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_currency(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_currency(bigint) TO authenticated;

-- rpc/set_exchange_rate.sql
CREATE FUNCTION public.set_exchange_rate(p_id_currency bigint, p_rate numeric, p_direction text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_base bigint; v_rate numeric;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND NOT is_base;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'a currency other than the base is needed', 'currency', p_id_currency); END IF;
  IF p_rate IS NULL OR p_rate <= 0 OR p_direction NOT IN ('base_per_unit', 'units_per_base') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a rate above 0, typed as base_per_unit or units_per_base', 'currency', p_id_currency);
  END IF;
  SELECT id INTO v_base FROM public.currency WHERE id_business = l.o_id_business AND is_base;
  v_rate := CASE p_direction WHEN 'base_per_unit' THEN p_rate ELSE pg_catalog.round(1 / p_rate, 15) END;
  IF v_rate <= 0 THEN PERFORM public.fn_raise('INVALID_VALUE', 'this rate is too small to save', 'currency', p_id_currency); END IF;
  PERFORM 1 FROM public.exchange_rate WHERE id_business = l.o_id_business AND id_currency_from = p_id_currency AND id_currency_to = v_base FOR UPDATE;
  INSERT INTO public.exchange_rate (id_business, id_currency_from, id_currency_to, rate, updated_by_staff, updated_at)
  VALUES (l.o_id_business, p_id_currency, v_base, v_rate, l.o_id_staff, pg_catalog.now())
  ON CONFLICT (id_business, id_currency_from, id_currency_to)
  DO UPDATE SET rate = EXCLUDED.rate, updated_by_staff = EXCLUDED.updated_by_staff, updated_at = EXCLUDED.updated_at
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'exchange_rate', v_id, 'update', pg_catalog.jsonb_build_object('id_currency', p_id_currency, 'rate', v_rate), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_exchange_rate(bigint, numeric, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_exchange_rate(bigint, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_exchange_rate(bigint, numeric, text) TO authenticated;

-- rpc/find_or_create_business_customer.sql
CREATE FUNCTION public.find_or_create_business_customer(p_name text, p_phone_number text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a name is 1 to 200 characters', NULL, NULL);
  END IF;
  IF NULLIF(pg_catalog.btrim(p_phone_number), '') IS NOT NULL THEN
    SELECT id INTO v_id FROM public.business_customer
     WHERE id_business = l.o_id_business AND phone_number = pg_catalog.btrim(p_phone_number) AND NOT is_deleted;
    IF FOUND THEN RETURN pg_catalog.jsonb_build_object('id', v_id, 'found', true); END IF;
  END IF;
  INSERT INTO public.business_customer (id_business, name, phone_number)
  VALUES (l.o_id_business, pg_catalog.btrim(p_name), NULLIF(pg_catalog.btrim(p_phone_number), '')) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.find_or_create_business_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.find_or_create_business_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.find_or_create_business_customer(text, text) TO authenticated;

-- rpc/update_business_customer.sql
CREATE FUNCTION public.update_business_customer(p_id_business_customer bigint, p_name text, p_phone_number text, p_note text,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_customers');

  SELECT pg_catalog.to_jsonb(c) INTO v_old FROM public.business_customer c
   WHERE c.id_business = l.o_id_business AND c.id = p_id_business_customer FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'customer not found', 'business_customer', p_id_business_customer); END IF;
  IF pg_catalog.char_length(pg_catalog.btrim(COALESCE(p_name, ''))) NOT BETWEEN 1 AND 200
     OR ((v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true))
     OR EXISTS (SELECT 1 FROM public.business_customer WHERE id_business = l.o_id_business AND phone_number = NULLIF(pg_catalog.btrim(p_phone_number), '')
                  AND NOT is_deleted AND id <> p_id_business_customer) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name and phone; a removed customer is not brought back', 'business_customer', p_id_business_customer);
  END IF;
  IF COALESCE(p_is_deleted, false) AND (v_old ->> 'debt')::bigint > 0 THEN
    PERFORM public.fn_raise('CUSTOMER_HAS_DEBT', 'this customer still owes money', 'business_customer', p_id_business_customer);
  END IF;
  UPDATE public.business_customer SET name = pg_catalog.btrim(p_name), phone_number = NULLIF(pg_catalog.btrim(p_phone_number), ''), note = p_note,
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted), is_deleted = COALESCE(p_is_deleted, is_deleted),
         deleted_at = CASE WHEN COALESCE(p_is_deleted, is_deleted) THEN COALESCE(deleted_at, pg_catalog.now()) END
   WHERE id_business = l.o_id_business AND id = p_id_business_customer;
  v_id := p_id_business_customer;
  PERFORM public.fn_log(l.o_id_business, 'business_customer', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old - 'phone_number', 'name', p_name, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_business_customer(bigint, text, text, text, boolean, boolean) TO authenticated;

-- rpc/add_staff.sql
CREATE FUNCTION public.add_staff(p_username text, p_password text, p_theme_id text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NOT NULL AND pg_catalog.char_length(p_password) < 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a password has at least 4 characters', 'staff', NULL);
  END IF;
  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', NULL); END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND username = v_user) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', NULL);
  END IF;
  INSERT INTO public.staff (id_business, username, password_hash, theme_id)
  VALUES (l.o_id_business, v_user, extensions.crypt(p_password, extensions.gen_salt('bf', 10)), p_theme_id) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'insert', pg_catalog.jsonb_build_object('username', v_user), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.add_staff(text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_staff(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_staff(text, text, text) TO authenticated;

-- rpc/update_staff.sql
CREATE FUNCTION public.update_staff(p_id_staff bigint, p_username text, p_password text, p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_user text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  SELECT pg_catalog.to_jsonb(s) - 'password_hash' INTO v_old FROM public.staff s WHERE s.id_business = l.o_id_business AND s.id = p_id_staff FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff); END IF;
  v_user := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  IF v_user !~ '^[a-z0-9._-]{3,50}$' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a username is 3 to 50 letters, digits, dots, dashes or underscores', 'staff', NULL);
  END IF;
  IF p_password IS NOT NULL AND pg_catalog.char_length(p_password) < 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a password has at least 4 characters', 'staff', NULL);
  END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed staff member is not brought back; add them again', 'staff', p_id_staff);
  END IF;
  IF v_old ->> 'username' IS NULL AND p_password IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a new login needs a password', 'staff', p_id_staff);
  END IF;
  IF EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND username = v_user AND id <> p_id_staff) THEN
    PERFORM public.fn_raise('USERNAME_TAKEN', 'this username is already used in this business', 'staff', p_id_staff);
  END IF;
  UPDATE public.staff SET username = v_user,
         password_hash = CASE WHEN p_password IS NULL THEN password_hash ELSE extensions.crypt(p_password, extensions.gen_salt('bf', 10)) END,
         is_deleted = COALESCE(p_is_deleted, is_deleted),
         is_active = COALESCE(p_is_active, is_active) AND NOT COALESCE(p_is_deleted, is_deleted)
   WHERE id_business = l.o_id_business AND id = p_id_staff;
  v_id := p_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('old_value', v_old, 'username', v_user, 'password_changed', p_password IS NOT NULL, 'is_active', p_is_active, 'is_deleted', p_is_deleted), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.update_staff(bigint, text, text, boolean, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.update_staff(bigint, text, text, boolean, boolean) TO authenticated;

-- rpc/set_owner_pos_login.sql
CREATE FUNCTION public.set_owner_pos_login(p_username text, p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);

  IF p_password IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'a password is needed', 'staff', l.o_id_staff); END IF;
  RETURN public.update_staff(l.o_id_staff, p_username, p_password, true, false);

END
$$;
ALTER FUNCTION public.set_owner_pos_login(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_owner_pos_login(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_owner_pos_login(text, text) TO authenticated;

-- rpc/set_staff_permission.sql
CREATE FUNCTION public.set_staff_permission(p_id_staff bigint, p_id_access_list bigint, p_is_active boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_admin boolean; v_code text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('grant_permissions');

  SELECT s.is_admin INTO v_admin FROM public.staff s WHERE s.id_business = l.o_id_business AND s.id = p_id_staff FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'staff member not found', 'staff', p_id_staff); END IF;
  IF v_admin THEN PERFORM public.fn_raise('ADMIN_LOCKED', 'the owner holds every permission', 'staff', p_id_staff); END IF;
  SELECT code INTO v_code FROM public.access_list WHERE id = p_id_access_list;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'permission not found', 'access_list', p_id_access_list); END IF;
  IF NOT public.fn_has_permission(l.o_id_business, l.o_id_staff, v_code) THEN
    PERFORM public.fn_raise('PERMISSION_NOT_HELD', pg_catalog.format('you do not hold %s, so you cannot give or take it', v_code), 'access_list', p_id_access_list);
  END IF;
  INSERT INTO public.access_permission (id_business, id_staff, id_access_list, is_active)
  VALUES (l.o_id_business, p_id_staff, p_id_access_list, COALESCE(p_is_active, false))
  ON CONFLICT (id_business, id_staff, id_access_list) DO UPDATE SET is_active = EXCLUDED.is_active, updated_at = pg_catalog.now()
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'access_permission', v_id, 'update', pg_catalog.jsonb_build_object('id_staff', p_id_staff, 'permission', v_code, 'is_active', p_is_active), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_staff_permission(bigint, bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_staff_permission(bigint, bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_staff_permission(bigint, bigint, boolean) TO authenticated;

-- rpc/set_my_theme.sql
CREATE FUNCTION public.set_my_theme(p_theme_id text, p_color_mode public.color_mode)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);

  IF p_color_mode IS NULL OR pg_catalog.char_length(COALESCE(p_theme_id, '')) > 60 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a mode; a theme id has at most 60 characters', 'staff', l.o_id_staff);
  END IF;
  UPDATE public.staff SET theme_id = p_theme_id, color_mode = p_color_mode WHERE id_business = l.o_id_business AND id = l.o_id_staff;
  v_id := l.o_id_staff;
  PERFORM public.fn_log(l.o_id_business, 'staff', v_id, 'update', pg_catalog.jsonb_build_object('theme_id', p_theme_id, 'color_mode', p_color_mode), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id);
END
$$;
ALTER FUNCTION public.set_my_theme(text, public.color_mode) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_theme(text, public.color_mode) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_theme(text, public.color_mode) TO authenticated;

-- rpc/add_product_image.sql
CREATE FUNCTION public.add_product_image(p_id_product bigint, p_is_main boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_path text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product AND NOT is_deleted;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'product not found', 'product', p_id_product); END IF;
  v_id := pg_catalog.nextval(pg_catalog.pg_get_serial_sequence('public.product_img', 'id'));
  v_path := l.o_id_business || '/products/' || p_id_product || '/' || v_id || '.webp';
  IF COALESCE(p_is_main, false) THEN
    UPDATE public.product_img SET is_main = false WHERE id_business = l.o_id_business AND id_product = p_id_product AND is_main;
  END IF;
  INSERT INTO public.product_img (id, id_business, id_product, local_path, cloud_path, is_uploaded, is_main)
  VALUES (v_id, l.o_id_business, p_id_product,
          CASE WHEN pg_catalog.current_setting('app.origin', true) = 'local' THEN 'products/' || p_id_product || '/' || v_id || '.webp' END,
          v_path, false, COALESCE(p_is_main, false));
  PERFORM public.fn_log(l.o_id_business, 'product_img', v_id, 'insert', pg_catalog.jsonb_build_object('id_product', p_id_product), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', v_id, 'cloud_path', v_path);
END
$$;
ALTER FUNCTION public.add_product_image(bigint, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.add_product_image(bigint, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.add_product_image(bigint, boolean) TO authenticated;

-- rpc/delete_product_image.sql
CREATE FUNCTION public.delete_product_image(p_id_product_img bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb; v_path text; v_local text;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  DELETE FROM public.product_img WHERE id_business = l.o_id_business AND id = p_id_product_img RETURNING cloud_path, local_path INTO v_path, v_local;
  IF v_path IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', 'photo not found', 'product_img', p_id_product_img); END IF;
  PERFORM public.fn_log(l.o_id_business, 'product_img', p_id_product_img, 'delete', pg_catalog.jsonb_build_object('cloud_path', v_path), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('cloud_path', v_path, 'local_path', v_local);
END
$$;
ALTER FUNCTION public.delete_product_image(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.delete_product_image(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.delete_product_image(bigint) TO authenticated;

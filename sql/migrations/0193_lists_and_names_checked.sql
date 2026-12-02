-- 0193_lists_and_names_checked
--
-- RUNS ON: both
-- WHAT:    fn_name_valid: a menu section's or product's name is exactly en, ar, syr and ku, each a text of at most 120
--          characters; create_menu, update_menu, create_product and update_product refuse anything else (INVALID_VALUE).
--          return_items refuses an item that is not an object with a whole-number line and a number quantity (INVALID_VALUE).
-- WHY:     REQUEST VALIDATION RULE: no request is trusted. Before, a name only had to contain the four keys: a fifth key, a
--          number or a list in place of a text, or 100,000 characters were saved, and every menu screen and ticket shows
--          them. Example: a broken tablet saves a dish's name as {"x": 1}; the Menu page shows "[object Object]". In
--          return_items a line written as text failed with a raw error ("Something went wrong").
-- SAFE:    The staff app sends the four languages as text of at most 120 characters (its name fields), and numbers for a
--          return; no saved name breaks the rule (checked on the development databases). The table rule for names comes in
--          a later update (SAFE CONSTRAINT RULE: menu and product are synced; pending-issues.md).
-- MATCHES: sql/rpc/fn_name_valid.sql, sql/rpc/create_menu.sql, sql/rpc/update_menu.sql, sql/rpc/create_product.sql,
--          sql/rpc/update_product.sql, sql/rpc/return_items.sql

-- sql/rpc/fn_name_valid.sql
CREATE FUNCTION public.fn_name_valid(p_name jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_typeof(p_name) = 'object'
    AND (SELECT pg_catalog.array_agg(k ORDER BY k) FROM pg_catalog.jsonb_object_keys(p_name) k) = ARRAY['ar', 'en', 'ku', 'syr']
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_name) e
                     WHERE pg_catalog.jsonb_typeof(e.value) <> 'string' OR pg_catalog.char_length(e.value #>> '{}') > 120), false)
$$;
ALTER FUNCTION public.fn_name_valid(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_name_valid(jsonb) FROM PUBLIC;

-- sql/rpc/create_menu.sql
CREATE OR REPLACE FUNCTION public.create_menu(p_request_key uuid, p_name jsonb)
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

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  INSERT INTO public.menu (id_business, name) VALUES (l.o_id_business, p_name) RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'menu', v_id, 'insert', pg_catalog.jsonb_build_object('name', p_name), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id));
END
$$;
ALTER FUNCTION public.create_menu(uuid, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_menu(uuid, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_menu(uuid, jsonb) TO authenticated;

-- sql/rpc/update_menu.sql
CREATE OR REPLACE FUNCTION public.update_menu(p_id_menu bigint, p_name jsonb, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(m) INTO v_old FROM public.menu m WHERE m.id_business = l.o_id_business AND m.id = p_id_menu FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', p_id_menu), 'menu', p_id_menu); END IF;
  -- only a changed name is checked, so a row saved before 0123 with an empty name can still be removed
  IF p_name IS DISTINCT FROM v_old -> 'name' AND NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF COALESCE(p_is_deleted, false) AND NOT (v_old ->> 'is_deleted')::boolean AND EXISTS (SELECT 1 FROM public.product p
       WHERE p.id_business = l.o_id_business AND p.id_menu = p_id_menu AND NOT p.is_deleted) THEN
    PERFORM public.fn_raise('SECTION_NOT_EMPTY', pg_catalog.format('menu %s still holds products: move or remove them first', p_id_menu), 'menu', p_id_menu);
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

-- sql/rpc/create_product.sql
CREATE OR REPLACE FUNCTION public.create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean)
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

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  IF NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF p_unit IS NULL OR p_is_prepared IS NULL THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose a unit and whether it is made in the kitchen', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted FOR SHARE;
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

-- sql/rpc/update_product.sql
CREATE OR REPLACE FUNCTION public.update_product(p_id_product bigint, p_id_menu bigint, p_name jsonb, p_unit public.product_unit, p_is_prepared boolean,
  p_is_active boolean, p_is_deleted boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_old jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');

  IF NOT public.fn_name_valid(p_name) THEN   -- the four languages, each text of at most 120 characters (0193)
    PERFORM public.fn_raise('INVALID_VALUE', 'the name is en, ar, syr and ku, each at most 120 characters', NULL, NULL);
  END IF;
  SELECT pg_catalog.to_jsonb(p) INTO v_old FROM public.product p WHERE p.id_business = l.o_id_business AND p.id = p_id_product FOR UPDATE;
  IF v_old IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  -- only a changed name is checked, so a row saved before 0123 with an empty name can still be removed
  IF p_name IS DISTINCT FROM v_old -> 'name' AND NOT public.fn_name_filled(p_name) THEN
    PERFORM public.fn_raise('NAME_REQUIRED', 'write the name in at least one language', NULL, NULL);
  END IF;
  IF (v_old ->> 'is_deleted')::boolean AND NOT COALESCE(p_is_deleted, true) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a removed product is not brought back; add a new one', 'product', p_id_product);
  END IF;
  -- a product moves only into a section still in use (SECTION EMPTY RULE, 0123); one already in a removed section (saved
  -- before 0123) may stay there while it is changed or removed
  PERFORM 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu
     AND (NOT is_deleted OR id = (v_old ->> 'id_menu')::bigint) FOR SHARE;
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

-- sql/rpc/return_items.sql
CREATE OR REPLACE FUNCTION public.return_items(p_request_key uuid, p_id_reservation bigint, p_items jsonb, p_back_to_stock boolean,
  p_refund_way public.payment_method, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  l record; v_prev jsonb; it jsonb; v_line bigint; v_qty numeric; v_total numeric; v_keep numeric; v_take numeric;
  row_ record; v_new bigint; v_parent bigint; r public.reservation%ROWTYPE; v_back jsonb;
  v_old_total bigint; v_dsc_old bigint; v_dsc_new bigint;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('corrections');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'return_items',
    pg_catalog.jsonb_build_object('r', p_id_reservation, 'i', p_items, 'b', p_back_to_stock, 'w', p_refund_way));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.btrim(COALESCE(p_note, '')) = '' THEN
    PERFORM public.fn_raise('NOTE_REQUIRED', 'a correction needs a note saying why', 'reservation', p_id_reservation);
  END IF;
  SELECT total INTO v_old_total FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'bill not found', 'reservation', p_id_reservation); END IF;
  IF p_items IS NULL OR pg_catalog.jsonb_typeof(p_items) <> 'array' OR pg_catalog.jsonb_array_length(p_items) = 0 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back', 'reservation', p_id_reservation);
  END IF;
  -- REQUEST VALIDATION RULE (0193): each item an object with a whole-number line and a number quantity; before 0193 a line
  -- written as text failed with a raw error ("Something went wrong") instead of saying what is wrong
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(p_items) e
              WHERE pg_catalog.jsonb_typeof(e) <> 'object' OR COALESCE(e ->> 'id_reservation_order', '') !~ '^[0-9]{1,18}$'
                 OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'choose the items that come back, each with how many', 'reservation', p_id_reservation);
  END IF;
  PERFORM 1 FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id IN (
     SELECT ro.id_product FROM public.reservation_order ro
      WHERE ro.id_business = l.o_id_business AND ro.id_reservation = p_id_reservation AND ro.parent_order_id IS NULL
        AND ro.id IN (SELECT (e ->> 'id_reservation_order')::bigint FROM pg_catalog.jsonb_array_elements(p_items) e))
   ORDER BY p.id FOR UPDATE;
  -- CLOSED BILL RULE: one of the two corrections allowed to change a closed bill (its line and discount guards)
  PERFORM pg_catalog.set_config('app.bill_correction', 'on', true);
  FOR it IN SELECT * FROM pg_catalog.jsonb_array_elements(p_items) LOOP
    v_line := (it ->> 'id_reservation_order')::bigint;
    v_qty := (it ->> 'quantity')::numeric;
    PERFORM public.fn_check_quantity(v_qty, 'reservation_order', v_line);   -- NUMBER LIMIT RULE (0144)
    PERFORM 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) ORDER BY id FOR UPDATE;
    SELECT SUM(quantity) INTO v_total FROM public.reservation_order WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
       AND (id = v_line OR parent_order_id = v_line) AND NOT is_deleted
       AND EXISTS (SELECT 1 FROM public.reservation_order p WHERE p.id_business = l.o_id_business AND p.id = v_line AND p.parent_order_id IS NULL AND NOT p.is_deleted);
    IF v_total IS NULL THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('line %s not found on this bill', v_line), 'reservation_order', v_line); END IF;
    IF v_qty IS NULL OR v_qty <= 0 OR v_qty > v_total THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s holds %s', v_line, v_total), 'reservation_order', v_line);
    END IF;
    v_keep := v_total - v_qty;
    -- the whole line leaves the bill; its stock goes back (or, for a full return of used goods, stays out as damage)
    UPDATE public.reservation_order SET is_deleted = true, is_wasted = (v_keep = 0 AND NOT COALESCE(p_back_to_stock, true)),
           deleted_by_staff = l.o_id_staff, updated_at = pg_catalog.now()
     WHERE id_business = l.o_id_business AND id = v_line;
    v_parent := NULL;
    FOR row_ IN SELECT * FROM public.reservation_order WHERE id_business = l.o_id_business AND (id = v_line OR parent_order_id = v_line) ORDER BY id LOOP
      v_take := LEAST(v_keep, row_.quantity);
      IF v_take > 0 THEN   -- the kept units go back on the bill from the same batch, at that batch's own cost
        INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, note, customer_number,
          id_staff, id_customer, id_product_prep, id_product_finish, parent_order_id, is_printed, id_menu, id_reservation_gift_receiver)
        VALUES (l.o_id_business, p_id_reservation, row_.id_product, v_take, row_.price_buy, row_.price_sell, row_.note, row_.customer_number,
          row_.id_staff, row_.id_customer, row_.id_product_prep, row_.id_product_finish, v_parent, true, row_.id_menu, row_.id_reservation_gift_receiver)
        RETURNING id INTO v_new;
        v_parent := COALESCE(v_parent, v_new);
        IF row_.id_product_finish IS NOT NULL THEN
          INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order)
          VALUES (l.o_id_business, row_.id_product_finish, 'sold', v_take, v_new);
        END IF;
        v_keep := v_keep - v_take;
      END IF;
      IF v_qty < v_total AND NOT COALESCE(p_back_to_stock, true) AND row_.id_product_finish IS NOT NULL AND row_.quantity - v_take > 0 THEN
        INSERT INTO public.product_finish_movement (id_business, id_product_finish, type, quantity, id_reservation_order, id_staff, note)
        VALUES (l.o_id_business, row_.id_product_finish, 'damaged', row_.quantity - v_take, row_.id, l.o_id_staff, 'returned used or broken');
      END IF;
    END LOOP;
  END LOOP;
  -- RETURN DISCOUNT RULE: a fixed discount was given for the items bought together, so it shrinks by the bill's share
  -- (at least 1, the table refuses 0); a bill that is now 0 keeps it, it is 0 either way. A percent discount already shrinks.
  SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
  IF r.total > 0 AND r.total < v_old_total THEN
    SELECT value INTO v_dsc_old FROM public.reservation_discount
     WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation AND type = 'amount';
    IF FOUND THEN
      UPDATE public.reservation_discount
         SET value = GREATEST(pg_catalog.round(v_dsc_old::numeric * r.total / v_old_total)::bigint, 1)
       WHERE id_business = l.o_id_business AND id_reservation = p_id_reservation
      RETURNING value INTO v_dsc_new;
      SELECT * INTO r FROM public.reservation WHERE id_business = l.o_id_business AND id = p_id_reservation;
    END IF;
  END IF;
  PERFORM pg_catalog.set_config('app.bill_correction', 'off', true);
  -- OPEN BILL RULE: a deposit is a payment. Giving back paid − final_total here would hand it out while the guest is still here.
  IF r.is_discharged THEN
    v_back := public.fn_money_back(l.o_id_business, l.o_id_staff, p_id_reservation, GREATEST(r.paid - r.final_total, 0), p_refund_way, p_note);
  ELSE
    v_back := pg_catalog.jsonb_build_object('debt', 0, 'write_off', 0, 'forgiven', 0, 'refund', 0);
  END IF;
  PERFORM public.fn_log(l.o_id_business, 'reservation', p_id_reservation, 'update', pg_catalog.jsonb_build_object(
    'return_items', p_items, 'back_to_stock', p_back_to_stock, 'money_back', v_back, 'note', p_note)
    || CASE WHEN v_dsc_new IS NOT NULL THEN pg_catalog.jsonb_build_object('discount',
         pg_catalog.jsonb_build_object('old_value', v_dsc_old, 'new_value', v_dsc_new)) ELSE '{}'::jsonb END, l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_reservation', p_id_reservation, 'money_back', v_back));
END
$$;
ALTER FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.return_items(uuid, bigint, jsonb, boolean, public.payment_method, text) TO authenticated;

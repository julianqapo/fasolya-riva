-- 0366_unit_piece_kilo_litre
--
-- RUNS ON: both
-- WHAT:    UNIT RULE (owner, 2026-12-16): the units are piece, kilo and litre only. Portion and
--          tray are removed: every product saved with one becomes piece (a portion is a piece; a
--          tray is counted as a piece). Gram and millilitre are removed: every gram product
--          becomes kilo and every millilitre product litre, with every quantity divided by 1000
--          and every price and cost of one unit multiplied by 1000, so 500 g in stock at 10 a
--          gram is 0.5 kg at 10,000 a kilo: the same amount of the same thing, the same money.
--          create_product, update_product and fn_receive_lines refuse the four dead units, and
--          create_product takes piece when no unit is chosen. Piece is whole numbers only,
--          refused in the database itself (fn_quantity_whole_piece, QUANTITY_WHOLE) on a batch, a
--          movement and a bill line, whoever sends it. Kilo and litre keep fractions (1.5 kg of
--          rice). The pending online line gets the same guard on the cloud (0367); its waiting lines were scaled first (0365).
-- WHY:     0.001 of a 150,000 phone billed as 0 and left 9.999 in stock. A counted thing cannot
--          be sold in fractions; weight and liquid can, in kilo and litre. Seven units made
--          staff choose between gram and kilo for the same flour.
-- SAFE:    a fractional piece quantity already saved stays until it moves; new fractional writes
--          are refused. Sync pushes skip the new guard, so a row saved on the local server never
--          stops the queue on the cloud. The enum keeps the dead 'portion', 'tray', 'g' and 'ml'
--          values: removing a value means recreating the type and every function that takes it;
--          nothing can write them after this migration, and existing rows are converted below.
--          The gram/millilitre scaling runs with app.correct_batch and app.reconcile on, so the
--          batch triggers recompute what is left and the cost of one unit from the scaled rows
--          and the product total is set once, scaled, never by adding a change. The movement
--          and bill-line lock triggers are dropped for the scaling and put back exactly; a
--          quantity in grams had 3 decimals, so in kilo it keeps gram precision (0.001 kg).
-- MATCHES: sql/tables/product.sql, sql/rpc/create_product.sql, sql/rpc/update_product.sql,
--          sql/rpc/fn_receive_lines.sql, sql/triggers/fn_quantity_whole_piece.sql
-- TESTS:   sql_test/attack/112_unit_whole_piece.sql

-- portion/tray become piece; gram/millilitre become kilo/litre with quantities and prices scaled.
-- The lock triggers would refuse these changes on a product or line with stock, a cost or a sale,
-- so they are dropped for this one conversion and put back exactly as they were.
SET LOCAL app.correct_batch = 'on';
SET LOCAL app.reconcile = 'on';

DROP TRIGGER IF EXISTS trg_product_lock_fields ON public.product;
DROP TRIGGER IF EXISTS trg_product_finish_movement_immutable ON public.product_finish_movement;
DROP TRIGGER IF EXISTS trg_reservation_order_lock_fields ON public.reservation_order;
DROP TRIGGER IF EXISTS trg_product_price_history ON public.product_price;

-- movements first, so a batch's item_left is recomputed from scaled movements
UPDATE public.product_finish_movement m SET quantity = m.quantity / 1000
  FROM public.product_finish b, public.product p
 WHERE b.id_business = m.id_business AND b.id = m.id_product_finish
   AND p.id_business = b.id_business AND p.id = b.id_product
   AND p.unit IN ('g', 'ml');

-- bill lines: quantity down, prices up, the line total the same
UPDATE public.reservation_order o
   SET quantity = o.quantity / 1000, price_buy = o.price_buy * 1000, price_sell = o.price_sell * 1000
  FROM public.product p
 WHERE p.id_business = o.id_business AND p.id = o.id_product
   AND p.unit IN ('g', 'ml');

-- batches: item_left and the cost of one unit are recomputed by their triggers from the scaled
-- quantity and movements; total_cost is the paper's total and does not change
UPDATE public.product_finish b SET quantity = b.quantity / 1000
  FROM public.product p
 WHERE p.id_business = b.id_business AND p.id = b.id_product
   AND p.unit IN ('g', 'ml');

-- the price of one unit and the kitchen cost of one unit
UPDATE public.product_price pp SET price = pp.price * 1000
  FROM public.product p
 WHERE p.id_business = pp.id_business AND p.id = pp.id_product
   AND p.unit IN ('g', 'ml');
UPDATE public.product_prep pp SET cost = pp.cost * 1000
  FROM public.product p
 WHERE p.id_business = pp.id_business AND p.id = pp.id_product
   AND p.unit IN ('g', 'ml');

-- the products themselves, last, so the updates above can still find them by their old unit
UPDATE public.product SET unit = 'piece' WHERE unit IN ('portion', 'tray');
UPDATE public.product
   SET unit = CASE unit WHEN 'g' THEN 'kg'::public.product_unit ELSE 'l'::public.product_unit END,
       item_left = item_left / 1000,
       low_stock_limit = low_stock_limit / 1000
 WHERE unit IN ('g', 'ml');

CREATE TRIGGER trg_product_lock_fields BEFORE UPDATE OF unit, is_prepared ON public.product
  FOR EACH ROW WHEN (OLD.unit IS DISTINCT FROM NEW.unit OR OLD.is_prepared IS DISTINCT FROM NEW.is_prepared)
  EXECUTE FUNCTION public.fn_product_lock_fields();
CREATE TRIGGER trg_product_finish_movement_immutable BEFORE UPDATE OR DELETE ON public.product_finish_movement
  FOR EACH ROW EXECUTE FUNCTION public.fn_raise_immutable();
CREATE TRIGGER trg_reservation_order_lock_fields BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.id_reservation IS DISTINCT FROM NEW.id_reservation OR OLD.id_product IS DISTINCT FROM NEW.id_product
                     OR OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.price_sell IS DISTINCT FROM NEW.price_sell
                     OR OLD.price_buy IS DISTINCT FROM NEW.price_buy OR OLD.id_product_finish IS DISTINCT FROM NEW.id_product_finish
                     OR OLD.id_product_prep IS DISTINCT FROM NEW.id_product_prep OR OLD.parent_order_id IS DISTINCT FROM NEW.parent_order_id)
 ) EXECUTE FUNCTION public.fn_reservation_order_lock_fields();
CREATE TRIGGER trg_product_price_history AFTER INSERT OR UPDATE ON public.product_price
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_product_price_history();

-- sql/rpc/create_product.sql
CREATE OR REPLACE FUNCTION public.create_product(p_request_key uuid, p_id_menu bigint, p_name jsonb, p_unit public.product_unit)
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
  -- UNIT RULE (owner, 2026-12-16, 0365): the unit is piece, kilo or litre; portion, tray, gram and
  -- millilitre cannot be set. Keeping the unit a row already has is not setting it, so an old row
  -- can still be renamed or removed.
  IF p_unit IN ('portion', 'tray', 'g', 'ml') AND p_unit::text IS DISTINCT FROM v_old ->> 'unit' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'the unit is piece, kilo or litre', 'product', p_id_product);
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
         -- a dish made in the kitchen has no stock, so no low stock limit either (0353)
         low_stock_limit = CASE WHEN COALESCE(p_is_prepared, is_prepared) THEN NULL ELSE low_stock_limit END,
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

-- sql/rpc/fn_receive_lines.sql
CREATE OR REPLACE FUNCTION public.fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE e jsonb; i integer; v_known bigint[] := '{}'; v_new boolean := false; v_bad boolean; v_d date; v_u public.product_unit;
  v_id bigint; v_ids bigint[] := '{}'; v_code text; v_had text; v_batch bigint; v_out jsonb := '[]'::jsonb;
BEGIN
  IF pg_catalog.jsonb_typeof(p_lines) IS DISTINCT FROM 'array' OR pg_catalog.jsonb_array_length(p_lines) NOT BETWEEN 1 AND 100 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'one to 100 lines', 'invoice', p_id_invoice);
  END IF;

  -- 1. every line's shape, before anything is read or saved (REQUEST VALIDATION RULE)
  FOR e, i IN SELECT x.v, x.n FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY x(v, n) LOOP
    IF pg_catalog.jsonb_typeof(e) IS DISTINCT FROM 'object'
       OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_object_keys(e) k
                   WHERE k NOT IN ('id_product', 'name', 'id_menu', 'unit', 'quantity', 'total', 'expiry', 'barcode'))
       OR pg_catalog.jsonb_typeof(e -> 'quantity') IS DISTINCT FROM 'number' OR pg_catalog.jsonb_typeof(e -> 'total') IS DISTINCT FROM 'number'
       OR COALESCE(pg_catalog.jsonb_typeof(e -> 'expiry'), 'null') NOT IN ('null', 'string')
       OR COALESCE(pg_catalog.jsonb_typeof(e -> 'barcode'), 'null') NOT IN ('null', 'string') THEN
      PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: only a product, quantity, total, expiry and barcode', i), 'invoice', p_id_invoice);
    END IF;
    IF e ? 'id_product' THEN
      -- a known product: its id, and nothing of a new one
      IF e ? 'name' OR e ? 'id_menu' OR e ? 'unit' OR COALESCE(e ->> 'id_product', '') !~ '^[0-9]{1,18}$' THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: a known product or a new one, not both', i), 'invoice', p_id_invoice);
      END IF;
      v_known := v_known || (e ->> 'id_product')::bigint;
    ELSE
      -- a new product: its name, section and unit
      v_bad := COALESCE(e ->> 'id_menu', '') !~ '^[0-9]{1,18}$' OR pg_catalog.jsonb_typeof(e -> 'unit') IS DISTINCT FROM 'string';
      IF NOT v_bad THEN
        BEGIN v_u := (e ->> 'unit')::public.product_unit; EXCEPTION WHEN OTHERS THEN v_bad := true; END;
      END IF;
      IF v_bad THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: a new product needs its section and unit', i), 'invoice', p_id_invoice);
      END IF;
      -- UNIT RULE (owner, 2026-12-16, 0365): the unit is piece, kilo or litre; portion, tray, gram
      -- and millilitre cannot be made here either
      IF v_u IN ('portion', 'tray', 'g', 'ml') THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the unit is piece, kilo or litre', i), 'invoice', p_id_invoice);
      END IF;
      IF NOT public.fn_name_valid(e -> 'name') THEN   -- the four languages, each text of at most 120 characters (0193)
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the name is en, ar, syr and ku', i), 'invoice', p_id_invoice);
      END IF;
      IF NOT public.fn_name_filled(e -> 'name') THEN
        PERFORM public.fn_raise('NAME_REQUIRED', pg_catalog.format('line %s: write the new product''s name', i), 'invoice', p_id_invoice);
      END IF;
      v_new := true;
    END IF;
    IF e ->> 'expiry' IS NOT NULL THEN
      v_bad := e ->> 'expiry' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
      IF NOT v_bad THEN
        BEGIN v_d := (e ->> 'expiry')::date; EXCEPTION WHEN OTHERS THEN v_bad := true; END;
      END IF;
      IF v_bad THEN
        PERFORM public.fn_raise('INVALID_VALUE', pg_catalog.format('line %s: the expiry is a day, YYYY-MM-DD', i), 'invoice', p_id_invoice);
      END IF;
    END IF;
    IF e ->> 'barcode' IS NOT NULL AND e ->> 'barcode' !~ '^[0-9A-Za-z._-]{3,64}$' THEN
      PERFORM public.fn_raise('BARCODE_INVALID', pg_catalog.format('line %s: a barcode is 3 to 64 letters or digits', i), 'invoice', p_id_invoice);
    END IF;
    -- a real number above 0, and a total of 0 or more (a jsonb number is never NaN)
    IF NOT ((e ->> 'quantity')::numeric > 0) OR (e ->> 'total')::numeric < 0 THEN
      PERFORM public.fn_raise('NEGATIVE_VALUE', pg_catalog.format('line %s: quantity more than 0 and the total 0 or more', i), 'invoice', p_id_invoice);
    END IF;
    PERFORM public.fn_check_quantity((e ->> 'quantity')::numeric, 'invoice', p_id_invoice);   -- NUMBER LIMIT RULE (0144)
    PERFORM public.fn_check_amount((e ->> 'total')::numeric, 'invoice', p_id_invoice);
  END LOOP;
  IF v_new AND NOT public.fn_has_permission(p_id_business, p_id_staff, 'manage_menu') THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'adding a new product needs the menu permission', 'staff', p_id_staff);
  END IF;

  -- 2. the known products, locked in id order before anything else (LOCK BEFORE READ)
  FOR v_id IN SELECT DISTINCT u FROM pg_catalog.unnest(v_known) u ORDER BY u LOOP
    PERFORM 1 FROM public.product WHERE id_business = p_id_business AND id = v_id AND NOT is_deleted FOR UPDATE;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', v_id), 'product', v_id); END IF;
    PERFORM 1 FROM public.product WHERE id_business = p_id_business AND id = v_id AND is_prepared;
    IF FOUND THEN PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', v_id); END IF;
  END LOOP;

  -- 3. each line's product: the new ones made, the barcodes given
  FOR e IN SELECT x.v FROM pg_catalog.jsonb_array_elements(p_lines) x(v) LOOP
    IF e ? 'id_product' THEN
      v_id := (e ->> 'id_product')::bigint;
    ELSE
      PERFORM 1 FROM public.menu WHERE id_business = p_id_business AND id = (e ->> 'id_menu')::bigint AND NOT is_deleted FOR SHARE;
      IF NOT FOUND THEN
        PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', e ->> 'id_menu'), 'menu', (e ->> 'id_menu')::bigint);
      END IF;
      INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared)
      VALUES (p_id_business, (e ->> 'id_menu')::bigint, e -> 'name', (e ->> 'unit')::public.product_unit, false)
      RETURNING id INTO v_id;
      PERFORM public.fn_log(p_id_business, 'product', v_id, 'insert',
        pg_catalog.jsonb_build_object('name', e -> 'name', 'unit', e ->> 'unit', 'is_prepared', false, 'id_invoice', p_id_invoice), p_id_staff, NULL);
    END IF;
    v_ids := v_ids || v_id;
    v_code := e ->> 'barcode';
    IF v_code IS NOT NULL THEN
      SELECT barcode INTO v_had FROM public.product WHERE id_business = p_id_business AND id = v_id;
      IF v_had IS NOT NULL AND v_had <> v_code THEN
        PERFORM public.fn_raise('PRODUCT_HAS_BARCODE', pg_catalog.format('product %s already has another barcode', v_id), 'product', v_id);
      END IF;
      IF v_had IS NULL THEN
        PERFORM 1 FROM public.product WHERE id_business = p_id_business AND barcode = v_code AND NOT is_deleted AND id <> v_id;
        IF FOUND THEN PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', v_id); END IF;
        BEGIN
          UPDATE public.product SET barcode = v_code WHERE id_business = p_id_business AND id = v_id;
        EXCEPTION WHEN unique_violation THEN   -- another tablet gave the code to another product in the same second
          PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', v_id);
        END;
        PERFORM public.fn_log(p_id_business, 'product', v_id, 'update', pg_catalog.jsonb_build_object('barcode', v_code), p_id_staff, NULL);
      END IF;
    END IF;
  END LOOP;

  -- 4. the batches, in the paper's order; cost and cost_base are derived from the total (BATCH TOTAL RULE)
  FOR e, i IN SELECT x.v, x.n FROM pg_catalog.jsonb_array_elements(p_lines) WITH ORDINALITY x(v, n) LOOP
    INSERT INTO public.product_finish (id_business, id_product, source, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
    VALUES (p_id_business, v_ids[i], 'purchase', p_id_invoice, (e ->> 'quantity')::numeric, 0, (e ->> 'total')::numeric, 0, 0, (e ->> 'expiry')::date)
    RETURNING id INTO v_batch;
    PERFORM public.fn_log(p_id_business, 'product_finish', v_batch, 'insert', pg_catalog.jsonb_build_object(
      'id_product', v_ids[i], 'quantity', (e ->> 'quantity')::numeric, 'total_cost', (e ->> 'total')::numeric, 'source', 'purchase',
      'id_invoice', p_id_invoice), p_id_staff, NULL);
    v_out := v_out || pg_catalog.jsonb_build_object('id_product', v_ids[i], 'id_product_finish', v_batch);
  END LOOP;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) FROM PUBLIC;

-- sql/triggers/fn_quantity_whole_piece.sql
CREATE FUNCTION public.fn_quantity_whole_piece()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_unit public.product_unit; v_id_product bigint;
BEGIN
  IF NEW.quantity = pg_catalog.trunc(NEW.quantity) THEN RETURN NEW; END IF;
  IF TG_TABLE_NAME = 'product_finish_movement' THEN
    SELECT id_product INTO v_id_product FROM public.product_finish
     WHERE id_business = NEW.id_business AND id = NEW.id_product_finish;
  ELSE
    v_id_product := NEW.id_product;
  END IF;
  SELECT unit INTO v_unit FROM public.product
   WHERE id_business = NEW.id_business AND id = v_id_product;
  IF v_unit = 'piece' THEN
    PERFORM public.fn_raise('QUANTITY_WHOLE',
      pg_catalog.format('a piece is counted in whole numbers, not %s', NEW.quantity),
      TG_TABLE_NAME, NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_quantity_whole_piece() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_quantity_whole_piece() FROM PUBLIC;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['product_finish', 'product_finish_movement', 'reservation_order'] LOOP
    EXECUTE pg_catalog.format('CREATE TRIGGER trg_%1$s_quantity_whole BEFORE INSERT OR UPDATE OF quantity ON public.%1$I
      FOR EACH ROW WHEN (pg_catalog.current_setting(''app.sync_push'', true) IS DISTINCT FROM ''on'' OR CURRENT_USER <> ''fasolya_sync_apply''::name)
      EXECUTE FUNCTION public.fn_quantity_whole_piece()', t);
  END LOOP;
END $$;

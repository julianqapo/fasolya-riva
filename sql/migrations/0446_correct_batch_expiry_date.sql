-- 0446_correct_batch_expiry_date.sql
--
-- RUNS ON:  both
-- WHAT:     Lets staff fix a mistyped or missing expiry date on an existing stock batch (even after units have already
--           been sold or moved) via correct_batch(p_id_product_finish, p_quantity, p_total_cost, p_note,
--           p_expiry_date DEFAULT NULL, p_set_expiry DEFAULT false), enforces the 2000–2199 date range on
--           product_finish.expiry_date via guard trigger fn_product_finish_expiry_range (DATABASE IS THE GATE RULE) as
--           well as in correct_batch, receive_stock and fn_receive_lines (EXPIRY_INVALID), and extends
--           trg_product_finish_supplier_removed_update so an expiry-only edit on a removed supplier's invoice is
--           refused with SUPPLIER_REMOVED.
-- WHY:      Inventory audit #3: product_finish.expiry_date was unlocked in trg_product_finish_lock_fields with the
--           comment "Can be corrected after saving", yet no RPC accepted expiry_date after insert. Once a single unit
--           was sold or moved, delete_unused_batch failed with BATCH_HAS_MOVEMENTS and a mistyped expiry (e.g.
--           0202-12-01 instead of 2027-12-01, or a wrong year) permanently broke FEFO ordering, expired-stock counts
--           and shelf-life alerts for the rest of the batch's life.
-- SAFE:     Uses a BEFORE INSERT / BEFORE UPDATE OF expiry_date guard trigger (skipping sync pushes and unchanged
--           expiry_date) instead of a table CHECK on an existing synced column (SAFE CONSTRAINT RULE): legacy batches
--           already saved with a mistyped year can still be sold, written off, and fixed via correct_batch, and an
--           older hybrid shop PC pushing a row to the cloud never jams sync_queue. correct_batch keeps its four
--           existing inputs in place and defaults p_expiry_date = NULL and p_set_expiry = false (old 4-arg callers keep
--           the batch's existing expiry_date untouched: Going back). The old 4-arg signature is dropped before creating
--           the 6-arg one so 4-arg calls are never ambiguous. An expiry-only correction does not change quantity or
--           total_cost, so fn_invoice_apply_stock and OVERPAY never trigger on paid invoices.
-- MATCHES:  sql/tables/product_finish.sql, sql/triggers/fn_product_finish_expiry_range.sql,
--           sql/triggers/fn_removed_supplier_stock_frozen.sql, sql/rpc/correct_batch.sql, sql/rpc/receive_stock.sql,
--           sql/rpc/fn_receive_lines.sql

-- triggers/fn_product_finish_expiry_range.sql: enforce 2000–2199 on new or changed expiry_date (skips sync pushes)
CREATE FUNCTION public.fn_product_finish_expiry_range()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.expiry_date IS NOT NULL AND NEW.expiry_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('EXPIRY_INVALID', 'an expiry day from 2000 to 2199', 'product_finish', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_product_finish_expiry_range() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_product_finish_expiry_range() FROM PUBLIC;

CREATE TRIGGER trg_product_finish_expiry_range_insert BEFORE INSERT ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.expiry_date IS NOT NULL)
  EXECUTE FUNCTION public.fn_product_finish_expiry_range();
CREATE TRIGGER trg_product_finish_expiry_range_update BEFORE UPDATE OF expiry_date ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
    AND NEW.expiry_date IS DISTINCT FROM OLD.expiry_date AND NEW.expiry_date IS NOT NULL)
  EXECUTE FUNCTION public.fn_product_finish_expiry_range();

-- triggers/fn_removed_supplier_stock_frozen.sql: also block expiry-only edits on a removed supplier's invoice
DROP TRIGGER trg_product_finish_supplier_removed_update ON public.product_finish;
CREATE TRIGGER trg_product_finish_supplier_removed_update BEFORE UPDATE ON public.product_finish
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND NEW.id_invoice IS NOT NULL
    AND (OLD.quantity IS DISTINCT FROM NEW.quantity OR OLD.total_cost IS DISTINCT FROM NEW.total_cost OR OLD.expiry_date IS DISTINCT FROM NEW.expiry_date))
  EXECUTE FUNCTION public.fn_removed_supplier_stock_frozen();

-- rpc/correct_batch.sql
DROP FUNCTION public.correct_batch(bigint, numeric, numeric, text);

CREATE FUNCTION public.correct_batch(p_id_product_finish bigint, p_quantity numeric, p_total_cost numeric,
  p_note text DEFAULT NULL, p_expiry_date date DEFAULT NULL, p_set_expiry boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; b public.product_finish%ROWTYPE; v_bills bigint[]; v_prod bigint; v_moved numeric; v_expiry date;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  SELECT pg_catalog.array_agg(DISTINCT id_reservation ORDER BY id_reservation) INTO v_bills FROM public.reservation_order
   WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish;
  PERFORM 1 FROM public.reservation WHERE id_business = l.o_id_business AND id = ANY (COALESCE(v_bills, '{}')) ORDER BY id FOR UPDATE;
  SELECT id_product INTO v_prod FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  IF FOUND THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND id = v_prod FOR UPDATE;
  END IF;
  SELECT * INTO b FROM public.product_finish WHERE id_business = l.o_id_business AND id = p_id_product_finish FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('batch %s not found', p_id_product_finish), 'product_finish', p_id_product_finish);
  END IF;
  IF EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish
               AND NOT (id_reservation = ANY (COALESCE(v_bills, '{}')))) THEN
    PERFORM public.fn_raise('BATCH_BUSY', 'a sale used this batch at the same moment; try again', 'product_finish', p_id_product_finish);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product_finish', p_id_product_finish);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product_finish', p_id_product_finish);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product_finish', p_id_product_finish);
  IF COALESCE(p_set_expiry, false) AND p_expiry_date IS NOT NULL
     AND p_expiry_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('EXPIRY_INVALID', 'an expiry day from 2000 to 2199', 'product_finish', p_id_product_finish);
  END IF;
  v_moved := COALESCE((SELECT SUM(quantity) FROM public.product_finish_movement
                        WHERE id_business = l.o_id_business AND id_product_finish = p_id_product_finish), 0);
  IF p_quantity < v_moved THEN
    PERFORM public.fn_raise('BATCH_TOO_SMALL', pg_catalog.format('%s already left this batch', v_moved), 'product_finish', p_id_product_finish);
  END IF;
  v_expiry := CASE WHEN COALESCE(p_set_expiry, false) THEN p_expiry_date ELSE b.expiry_date END;
  PERFORM pg_catalog.set_config('app.correct_batch', 'on', true);
  -- its triggers derive cost and cost_base from the total (BATCH TOTAL RULE) and redo item_left and the invoice
  UPDATE public.product_finish SET quantity = p_quantity, total_cost = p_total_cost, expiry_date = v_expiry
   WHERE id_business = l.o_id_business AND id = p_id_product_finish;
  UPDATE public.reservation_order ro SET price_buy = pf.cost_base, updated_at = pg_catalog.now()
    FROM public.product_finish pf
   WHERE ro.id_business = l.o_id_business AND ro.id_product_finish = p_id_product_finish
     AND pf.id_business = ro.id_business AND pf.id = ro.id_product_finish AND ro.price_buy <> pf.cost_base;
  PERFORM pg_catalog.set_config('app.correct_batch', 'off', true);
  PERFORM public.fn_log(l.o_id_business, 'product_finish', p_id_product_finish, 'update',
    pg_catalog.jsonb_build_object(
      'quantity', pg_catalog.jsonb_build_object('old_value', b.quantity, 'new_value', p_quantity),
      'total_cost', pg_catalog.jsonb_build_object('old_value', b.total_cost, 'new_value', p_total_cost), 'note', p_note)
    || CASE WHEN COALESCE(p_set_expiry, false) AND b.expiry_date IS DISTINCT FROM v_expiry
            THEN pg_catalog.jsonb_build_object('expiry_date', pg_catalog.jsonb_build_object('old_value', b.expiry_date, 'new_value', v_expiry))
            ELSE '{}'::jsonb END,
    l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id_product_finish', p_id_product_finish);
END
$$;
ALTER FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.correct_batch(bigint, numeric, numeric, text, date, boolean) TO authenticated;

-- rpc/receive_stock.sql
CREATE OR REPLACE FUNCTION public.receive_stock(p_request_key uuid, p_id_product bigint, p_quantity numeric, p_total_cost numeric,
  p_id_invoice bigint DEFAULT NULL, p_expiry_date date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; p public.product%ROWTYPE;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock', pg_catalog.jsonb_build_object(
    'p', p_id_product, 'q', p_quantity, 'c', p_total_cost, 'i', p_id_invoice, 'e', p_expiry_date));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  SELECT * INTO p FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product FOR UPDATE;
  IF NOT FOUND OR p.is_deleted THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;
  IF p.is_prepared THEN
    PERFORM public.fn_raise('PRODUCT_IS_PREPARED', 'a product made in the kitchen has no stock', 'product', p_id_product);
  END IF;
  -- REQUEST VALIDATION RULE: a real number above 0 (NaN passes "<= 0")
  IF p_quantity IS NULL OR NOT (p_quantity > 0 AND p_quantity < 'Infinity') OR p_total_cost IS NULL OR p_total_cost < 0 THEN
    PERFORM public.fn_raise('NEGATIVE_VALUE', 'quantity must be more than 0 and the total 0 or more', 'product', p_id_product);
  END IF;
  PERFORM public.fn_check_quantity(p_quantity, 'product', p_id_product);   -- NUMBER LIMIT RULE (0144)
  PERFORM public.fn_check_amount(p_total_cost, 'product', p_id_product);
  IF p_expiry_date IS NOT NULL AND p_expiry_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('EXPIRY_INVALID', 'an expiry day from 2000 to 2199', 'product', p_id_product);
  END IF;
  IF p_id_invoice IS NULL THEN   -- STOCK FROM AN INVOICE RULE (0371); trg_product_finish_not_prepared is the backstop
    PERFORM public.fn_raise('BATCH_NEEDS_INVOICE', 'stock comes in only on a supplier''s invoice', 'product', p_id_product);
  END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  -- cost and cost_base are derived from the total by trg_product_finish_set_cost_base (BATCH TOTAL RULE)
  INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
  VALUES (l.o_id_business, p_id_product, p_id_invoice, p_quantity, 0, p_total_cost, 0, 0, p_expiry_date)
  RETURNING id INTO v_id;
  PERFORM public.fn_log(l.o_id_business, 'product_finish', v_id, 'insert', pg_catalog.jsonb_build_object(
    'id_product', p_id_product, 'quantity', p_quantity, 'total_cost', p_total_cost, 'id_invoice', p_id_invoice), l.o_id_staff, NULL);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_product_finish', v_id));
END
$$;
ALTER FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock(uuid, bigint, numeric, numeric, bigint, date) TO authenticated;

-- rpc/fn_receive_lines.sql
CREATE OR REPLACE FUNCTION public.fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE e jsonb; i integer; v_known bigint[] := '{}'; v_new boolean := false; v_bad boolean; v_d date; v_u public.product_unit;
  v_id bigint; v_ids bigint[] := '{}'; v_code text; v_had text; v_batch bigint; v_out jsonb := '[]'::jsonb;
  v_made jsonb := '{}'::jsonb; v_key text;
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
      -- UNIT RULE (owner, 2026-12-16, 0366): the unit is piece, kilo or litre; portion, tray, gram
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
      IF v_d NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
        PERFORM public.fn_raise('EXPIRY_INVALID', pg_catalog.format('line %s: an expiry day from 2000 to 2199', i), 'invoice', p_id_invoice);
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
      -- the same new product on an earlier line of this paper (the same section, unit and name in the four languages,
      -- spaces around and capitals aside) is that product: one product with two batches, never two products (0374)
      v_key := pg_catalog.jsonb_build_array((e ->> 'id_menu')::bigint, e ->> 'unit',
        pg_catalog.lower(pg_catalog.btrim(e -> 'name' ->> 'en')), pg_catalog.lower(pg_catalog.btrim(e -> 'name' ->> 'ar')),
        pg_catalog.lower(pg_catalog.btrim(e -> 'name' ->> 'syr')), pg_catalog.lower(pg_catalog.btrim(e -> 'name' ->> 'ku')))::text;
      v_id := (v_made ->> v_key)::bigint;
      IF v_id IS NULL THEN
        PERFORM 1 FROM public.menu WHERE id_business = p_id_business AND id = (e ->> 'id_menu')::bigint AND NOT is_deleted FOR SHARE;
        IF NOT FOUND THEN
          PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('menu %s not found', e ->> 'id_menu'), 'menu', (e ->> 'id_menu')::bigint);
        END IF;
        INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared)
        VALUES (p_id_business, (e ->> 'id_menu')::bigint, e -> 'name', (e ->> 'unit')::public.product_unit, false)
        RETURNING id INTO v_id;
        PERFORM public.fn_log(p_id_business, 'product', v_id, 'insert',
          pg_catalog.jsonb_build_object('name', e -> 'name', 'unit', e ->> 'unit', 'is_prepared', false, 'id_invoice', p_id_invoice), p_id_staff, NULL);
        v_made := v_made || pg_catalog.jsonb_build_object(v_key, v_id);
      END IF;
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
    INSERT INTO public.product_finish (id_business, id_product, id_invoice, quantity, item_left, total_cost, cost, cost_base, expiry_date)
    VALUES (p_id_business, v_ids[i], p_id_invoice, (e ->> 'quantity')::numeric, 0, (e ->> 'total')::numeric, 0, 0, (e ->> 'expiry')::date)
    RETURNING id INTO v_batch;
    PERFORM public.fn_log(p_id_business, 'product_finish', v_batch, 'insert', pg_catalog.jsonb_build_object(
      'id_product', v_ids[i], 'quantity', (e ->> 'quantity')::numeric, 'total_cost', (e ->> 'total')::numeric,
      'id_invoice', p_id_invoice), p_id_staff, NULL);
    v_out := v_out || pg_catalog.jsonb_build_object('id_product', v_ids[i], 'id_product_finish', v_batch);
  END LOOP;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_receive_lines(bigint, bigint, bigint, jsonb) FROM PUBLIC;

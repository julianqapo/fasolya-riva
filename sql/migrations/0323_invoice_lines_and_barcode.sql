-- 0323_invoice_lines_and_barcode.sql
--
-- RUNS ON:  both
-- WHAT:     A product gets its barcode (product.barcode: 3 to 64 letters, digits, dot, hyphen or underscore by the table,
--           product_barcode_format; one product per code among those in use, product_barcode_key). A supplier's whole paper
--           is saved in one go: create_invoice_with_stock opens the invoice with every product on it, receive_stock_lines
--           adds more to one already open, both through fn_receive_lines (known or new products, each batch's expiry, a
--           barcode for the product; all or nothing). set_product_barcode gives, changes or clears a product's code from the
--           Menu page (INVOICE LINES RULE).
-- WHY:      owner, 2026-12-14: "it should show the entire thing all in one modal, the user should be able to add new
--           products or existing products, specify the expiry date, and be able to also scan the product barcode"; the
--           barcode is saved on the product, scanning works with the camera and a scanner gun, and the save is all or
--           nothing. Example: Al-Noor's paper of 6 lines is saved whole or not at all; before, the internet dropping on
--           line 3 left an invoice of 2 products.
-- SAFE:     the column is new and empty, so its CHECK and unique index break no saved row (the CHECK NOT VALID all the same,
--           SAFE CONSTRAINT RULE). A shop PC still on the version before never sends the column, so the cloud never
--           receives a code it refuses. The new functions are new names, so no app on the version before changes shape
--           (Going back); create_invoice and receive_stock stay as they are.
-- MATCHES:  sql/tables/product.sql, sql/rpc/fn_receive_lines.sql, sql/rpc/create_invoice_with_stock.sql,
--           sql/rpc/receive_stock_lines.sql, sql/rpc/set_product_barcode.sql

ALTER TABLE public.product ADD COLUMN barcode text NULL;
ALTER TABLE public.product ADD CONSTRAINT product_barcode_format
  CHECK (barcode IS NULL OR barcode ~ '^[0-9A-Za-z._-]{3,64}$') NOT VALID;
CREATE UNIQUE INDEX product_barcode_key ON public.product (id_business, barcode) WHERE barcode IS NOT NULL AND NOT is_deleted;

-- rpc/fn_receive_lines.sql
CREATE FUNCTION public.fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb)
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

-- rpc/create_invoice_with_stock.sql
CREATE FUNCTION public.create_invoice_with_stock(p_request_key uuid, p_id_supplier bigint, p_id_currency bigint, p_due_date date, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_num bigint; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'create_invoice_with_stock',
    pg_catalog.jsonb_build_object('s', p_id_supplier, 'c', p_id_currency, 'd', p_due_date, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF p_due_date NOT BETWEEN DATE '2000-01-01' AND DATE '2199-12-31' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a due day from 2000 to 2199', NULL, NULL);
  END IF;
  PERFORM 1 FROM public.supplier WHERE id_business = l.o_id_business AND id = p_id_supplier AND is_active AND NOT is_deleted;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('supplier %s not found', p_id_supplier), 'supplier', p_id_supplier);
  END IF;
  PERFORM 1 FROM public.currency WHERE id_business = l.o_id_business AND id = p_id_currency AND is_active;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('currency %s not found', p_id_currency), 'currency', p_id_currency);
  END IF;
  INSERT INTO public.invoice (id_business, id_supplier, id_currency, exchange_rate, inv_num, due_date)
  VALUES (l.o_id_business, p_id_supplier, p_id_currency, public.fn_current_rate(l.o_id_business, p_id_currency), 0, p_due_date)
  RETURNING id, inv_num INTO v_id, v_num;
  PERFORM public.fn_log(l.o_id_business, 'invoice', v_id, 'insert',
    pg_catalog.jsonb_build_object('id_supplier', p_id_supplier, 'id_currency', p_id_currency, 'inv_num', v_num, 'due_date', p_due_date), l.o_id_staff, NULL);
  v_out := public.fn_receive_lines(l.o_id_business, l.o_id_staff, v_id, p_lines);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key,
    pg_catalog.jsonb_build_object('id_invoice', v_id, 'inv_num', v_num, 'batches', v_out));
END
$$;
ALTER FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_invoice_with_stock(uuid, bigint, bigint, date, jsonb) TO authenticated;

-- rpc/receive_stock_lines.sql
CREATE FUNCTION public.receive_stock_lines(p_request_key uuid, p_id_invoice bigint, p_lines jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('receive_stock');
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'receive_stock_lines',
    pg_catalog.jsonb_build_object('i', p_id_invoice, 'l', p_lines));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  PERFORM 1 FROM public.invoice WHERE id_business = l.o_id_business AND id = p_id_invoice;
  IF NOT FOUND THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('invoice %s not found', p_id_invoice), 'invoice', p_id_invoice);
  END IF;
  v_out := public.fn_receive_lines(l.o_id_business, l.o_id_staff, p_id_invoice, p_lines);
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id_invoice', p_id_invoice, 'batches', v_out));
END
$$;
ALTER FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.receive_stock_lines(uuid, bigint, jsonb) TO authenticated;

-- rpc/set_product_barcode.sql
CREATE FUNCTION public.set_product_barcode(p_id_product bigint, p_barcode text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old text; v_new text := NULLIF(pg_catalog.btrim(p_barcode), '');
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  IF v_new IS NOT NULL AND v_new !~ '^[0-9A-Za-z._-]{3,64}$' THEN
    PERFORM public.fn_raise('BARCODE_INVALID', 'a barcode is 3 to 64 letters or digits', 'product', p_id_product);
  END IF;
  SELECT p.barcode INTO v_old FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id = p_id_product AND NOT p.is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  IF v_old IS NOT DISTINCT FROM v_new THEN RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'barcode', v_new); END IF;
  IF v_new IS NOT NULL THEN
    PERFORM 1 FROM public.product WHERE id_business = l.o_id_business AND barcode = v_new AND NOT is_deleted AND id <> p_id_product;
    IF FOUND THEN PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', p_id_product); END IF;
  END IF;
  BEGIN
    UPDATE public.product SET barcode = v_new WHERE id_business = l.o_id_business AND id = p_id_product;
  EXCEPTION WHEN unique_violation THEN   -- another tablet gave the code to another product in the same second
    PERFORM public.fn_raise('BARCODE_TAKEN', 'another product has this barcode', 'product', p_id_product);
  END;
  PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update',
    pg_catalog.jsonb_build_object('old_value', pg_catalog.jsonb_build_object('barcode', v_old), 'barcode', v_new), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_product, 'barcode', v_new);
END
$$;
ALTER FUNCTION public.set_product_barcode(bigint, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_barcode(bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_barcode(bigint, text) TO authenticated;

-- fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Every product of one supplier's paper saved on its invoice at once (INVOICE LINES RULE, 0323): each line a
--            batch at the total the supplier charged for it (BATCH TOTAL RULE), with its expiry; a line may add a product
--            the business never had (its name, menu section and unit), and may give the product its barcode, saved on the
--            product (product.barcode), so scanning it on the next paper picks it at once. All or nothing: one wrong line
--            saves no line, no product and no barcode. Why (owner, 2026-12-14): one window for the whole paper, products new
--            or known, their expiry and their scanned barcode. Example: Al-Noor's paper has 10 water bottles at 20,000 and
--            a new "Saffron 5 g" at 30,000; both are saved, or neither.
--            The same new product on two lines of one paper (the same name, menu section and unit) is ONE product with
--            two batches (owner, 2026-12-19, 0374): the later line uses the product the earlier line made. Names are
--            compared in the four languages, without the spaces around them and without capitals. Why: a line holds one
--            expiry, so a new product delivered with two expiry dates is typed on two lines, and the second line cannot
--            pick a product that is not saved yet. Example: new "Basmati rice", 10 kg expiring in March and 10 kg in
--            June; each line used to make its own "Basmati rice" with 10 kg, so selling one never lowered the other.
-- INPUTS:    the business and staff (from the caller's login), the invoice (the caller checked it is this business's),
--            the list: [{"id_product"} or {"name" (en, ar, syr, ku), "id_menu", "unit"}, "quantity", "total", "expiry"
--            ("YYYY-MM-DD" or none), "barcode" (or none)], 1 to 100 lines. Only those keys (MINIMUM INPUT RULE: the total is
--            the supplier's price, which only the user knows)
-- OUTPUT:    [{"id_product", "id_product_finish"}], one per line, in the order sent
-- TABLES:    product (insert, barcode update), menu (read), product_finish (insert), log
-- LOCKS:     the caller holds the business lock (fn_staff_login); the known products FOR UPDATE in id order, before anything
--            else (LOCK BEFORE READ: two papers naming the same two products never lock them in opposite orders), then each
--            new product's section FOR SHARE, then the batches (their triggers lock the invoice): business → product →
--            menu section → batch → invoice, the rule's order
-- CHECKS:    the shape of every line before anything is read: an object of only the keys above, a known product or a new
--            one (never both), numbers as numbers, an expiry that is a day (INVALID_VALUE) in 2000–2199 (EXPIRY_INVALID, 0446); quantity above 0 and total 0 or
--            more (NEGATIVE_VALUE); NUMBER LIMIT RULE (fn_check_quantity, fn_check_amount); a new product needs
--            'manage_menu' (NO_PERMISSION), a name of the four languages filled in one (INVALID_VALUE, NAME_REQUIRED), the
--            unit piece, kilo or litre (INVALID_VALUE, UNIT RULE, 0366) and a
--            section in use (NOT_FOUND); a new product an earlier line of this paper already made is that product, never
--            a second one (0374), and its barcode follows the rules of a product that has one; a known product of this business, not removed (NOT_FOUND), not made in the kitchen
--            (PRODUCT_IS_PREPARED); a barcode of 3 to 64 letters, digits, dot, hyphen or underscore (BARCODE_INVALID), on no
--            other product in use (BARCODE_TAKEN, also when two lines give one code to two products), and never replacing
--            a product's own other barcode (PRODUCT_HAS_BARCODE: a wrong code is changed in the Menu page,
--            set_product_barcode). The tables hold the same: product_barcode_format, product_barcode_key, and every rule of
--            product and product_finish
-- CALLED BY: create_invoice_with_stock, receive_stock_lines
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    INVALID_VALUE, EXPIRY_INVALID (0446), NEGATIVE_VALUE, QUANTITY_DECIMALS, NUMBER_TOO_BIG, AMOUNT_DECIMALS, NO_PERMISSION, NAME_REQUIRED,
--            NOT_FOUND, PRODUCT_IS_PREPARED, BARCODE_INVALID, BARCODE_TAKEN, PRODUCT_HAS_BARCODE, SUPPLIER_REMOVED and
--            SUBSCRIPTION_EXPIRED (by the tables)

CREATE FUNCTION public.fn_receive_lines(p_id_business bigint, p_id_staff bigint, p_id_invoice bigint, p_lines jsonb)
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

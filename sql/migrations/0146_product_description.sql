-- 0146_product_description
--
-- RUNS ON: both
-- WHAT:    A product gets a description: the short line under a dish in the customer app's menu, per language
--          ({en, ar, syr, ku}, any of them, at most 120 characters each). The table holds the rule itself
--          (product_description_check through fn_description_ok); the owner writes it with set_product_description (the
--          Menu page's product window); list_menu_products returns it to the Menu page.
-- WHY:     Owner's decision, 2026-11-27: the customer app is built exactly as designed, and the design shows a line under
--          each dish ("Lamb, chicken and kofta, with grilled tomato"). Example: a customer who does not know "Mixed grill"
--          reads what is on the plate and orders it.
-- SAFE:    A new column that is empty on every row, so the CHECK (NOT VALID: SAFE CONSTRAINT RULE) cannot fail on old rows,
--          and a shop on the old version never writes it (sync sends only the columns it has: apply_sync_batch). A new
--          function, and list_menu_products keeps its inputs (it only returns one more field).
-- MATCHES: sql/tables/product.sql, sql/rpc/fn_description_ok.sql, sql/rpc/set_product_description.sql,
--          sql/rpc/list_menu_products.sql

-- sql/rpc/fn_description_ok.sql
CREATE FUNCTION public.fn_description_ok(p_description jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_description IS NULL OR (pg_catalog.jsonb_typeof(p_description) = 'object' AND p_description <> '{}'::jsonb
    AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_description) e
                     WHERE e.key NOT IN ('en', 'ar', 'syr', 'ku') OR pg_catalog.jsonb_typeof(e.value) <> 'string'
                        OR pg_catalog.char_length(e.value #>> '{}') NOT BETWEEN 1 AND 120))
$$;
ALTER FUNCTION public.fn_description_ok(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_description_ok(jsonb) FROM PUBLIC;

-- sql/tables/product.sql
ALTER TABLE public.product ADD COLUMN description jsonb;
ALTER TABLE public.product ADD CONSTRAINT product_description_check CHECK (public.fn_description_ok(description)) NOT VALID;

-- sql/rpc/set_product_description.sql
CREATE FUNCTION public.set_product_description(p_id_product bigint, p_description jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_old jsonb; v_new jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('manage_menu');
  IF p_description IS NOT NULL AND (pg_catalog.jsonb_typeof(p_description) <> 'object'
     OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each(p_description) e
                 WHERE e.key NOT IN ('en', 'ar', 'syr', 'ku') OR pg_catalog.jsonb_typeof(e.value) <> 'string')) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a description is {en, ar, syr, ku} as text', NULL, NULL);
  END IF;
  -- blank languages are dropped (a description of only spaces is no description); all blank clears it
  SELECT pg_catalog.jsonb_object_agg(e.key, pg_catalog.btrim(e.value)) INTO v_new
    FROM pg_catalog.jsonb_each_text(COALESCE(p_description, '{}'::jsonb)) e WHERE pg_catalog.btrim(e.value) <> '';
  IF EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(COALESCE(v_new, '{}'::jsonb)) e WHERE pg_catalog.char_length(e.value) > 120) THEN
    PERFORM public.fn_raise('DESCRIPTION_TOO_LONG', 'a description has at most 120 characters in each language', NULL, NULL);
  END IF;
  SELECT p.description INTO v_old FROM public.product p
   WHERE p.id_business = l.o_id_business AND p.id = p_id_product AND NOT p.is_deleted FOR UPDATE;
  IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product); END IF;
  UPDATE public.product SET description = v_new WHERE id_business = l.o_id_business AND id = p_id_product;
  PERFORM public.fn_log(l.o_id_business, 'product', p_id_product, 'update',
    pg_catalog.jsonb_build_object('old_value', pg_catalog.jsonb_build_object('description', v_old), 'description', v_new), l.o_id_staff, NULL);
  RETURN pg_catalog.jsonb_build_object('id', p_id_product);
END
$$;
ALTER FUNCTION public.set_product_description(bigint, jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_product_description(bigint, jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_product_description(bigint, jsonb) TO authenticated;

-- sql/rpc/list_menu_products.sql
CREATE OR REPLACE FUNCTION public.list_menu_products(p_id_menu bigint, p_search text, p_sort text, p_descending boolean, p_language text,
  p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_costs boolean; v_pat text; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('name', 'section', 'kind', 'price', 'cost', 'stock') OR p_language IS NULL
     OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR p_descending IS NULL
     OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and language, a search of at most 100 characters, an offset of 0 to 100,000',
      NULL, NULL);
  END IF;
  IF p_id_menu IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.menu WHERE id_business = l.o_id_business AND id = p_id_menu AND NOT is_deleted) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('section %s not found', p_id_menu), 'menu', p_id_menu);
  END IF;
  -- the same people product_prep's read policy lets in; the order alone would tell which dish costs most (COST READ RULE)
  v_costs := public.fn_has_permission(l.o_id_business, l.o_id_staff, 'view_reports')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'manage_menu');
  IF p_sort = 'cost' AND NOT v_costs THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission view_reports or manage_menu needed to sort by kitchen cost', 'staff', l.o_id_staff);
  END IF;
  -- the typed text matches anywhere in the name, in any language; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH shown AS (
    SELECT p.id, p.id_menu, p.name, p.description, m.name AS section, p.unit, p.is_prepared, p.is_active, pr.price,
           CASE WHEN v_costs THEN pp.cost END AS cost, p.item_left AS stock,
           (pp.id IS NOT NULL
            OR EXISTS (SELECT 1 FROM public.product_finish f WHERE f.id_business = p.id_business AND f.id_product = p.id)
            OR EXISTS (SELECT 1 FROM public.reservation_order o WHERE o.id_business = p.id_business AND o.id_product = p.id)) AS locked,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort,
           COALESCE(NULLIF(m.name ->> p_language, ''), NULLIF(m.name ->> 'ar', ''), NULLIF(m.name ->> 'en', ''),
                    NULLIF(m.name ->> 'syr', ''), m.name ->> 'ku') AS section_sort
      FROM public.product p
      JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu
      LEFT JOIN public.product_price pr ON pr.id_business = p.id_business AND pr.id_product = p.id
      LEFT JOIN public.product_prep pp ON pp.id_business = p.id_business AND pp.id_product = p.id
     WHERE p.id_business = l.o_id_business AND NOT p.is_deleted
       AND (p_id_menu IS NULL OR p.id_menu = p_id_menu)
       AND (v_pat IS NULL OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(p.name) n WHERE n.value ILIKE v_pat))
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'price' THEN price WHEN 'cost' THEN cost END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'price' THEN price WHEN 'cost' THEN cost END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'stock' THEN stock END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'stock' THEN stock END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'kind' THEN is_prepared END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'kind' THEN is_prepared END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'id_menu', id_menu, 'name', name, 'description', description, 'section', section,
              'unit', unit, 'is_prepared', is_prepared, 'is_active', is_active, 'price', price, 'cost', cost, 'stock', stock, 'locked', locked) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'costs_seen', v_costs)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer) TO authenticated;

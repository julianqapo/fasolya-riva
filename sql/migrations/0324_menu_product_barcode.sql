-- 0324_menu_product_barcode.sql
--
-- RUNS ON:  both
-- WHAT:     list_menu_products returns each row's barcode (product.barcode, 0323), and its search also matches a barcode.
-- WHY:      a product keeps the first barcode saved on it (INVOICE LINES RULE: a paper never replaces one), so a wrong one
--           must be seen and corrected in Menu's product window (set_product_barcode), and a scanner gun in Menu's search
--           finds the product. Example: the box of rice was scanned on the line of sugar; the owner opens sugar in Menu,
--           sees rice's code and clears it.
-- MATCHES:  sql/rpc/list_menu_products.sql
CREATE OR REPLACE FUNCTION public.list_menu_products(p_id_menu bigint, p_search text, p_sort text, p_descending boolean, p_language text,
  p_offset integer, p_on_sale boolean DEFAULT NULL)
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
    SELECT p.id, p.id_menu, p.name, p.description, p.barcode, m.name AS section, p.unit, p.is_prepared, p.is_active, pr.price,
           CASE WHEN v_costs THEN pp.cost END AS cost, p.item_left AS stock,
           public.fn_sale_reasons(p.id_business, p.id) AS reasons,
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
       AND (v_pat IS NULL OR EXISTS (SELECT 1 FROM pg_catalog.jsonb_each_text(p.name) n WHERE n.value ILIKE v_pat) OR p.barcode ILIKE v_pat)
  ), filtered AS (   -- on sale: active and nothing missing (fn_sale_reasons)
    SELECT shown.*, (shown.is_active AND pg_catalog.cardinality(shown.reasons) = 0) AS on_sale FROM shown
  ), chosen AS (
    SELECT * FROM filtered WHERE p_on_sale IS NULL OR on_sale = p_on_sale
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT chosen.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name_sort WHEN 'section' THEN section_sort END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'price' THEN price WHEN 'cost' THEN cost END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'price' THEN price WHEN 'cost' THEN cost END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'stock' THEN stock END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'stock' THEN stock END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'kind' THEN is_prepared END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'kind' THEN is_prepared END DESC NULLS LAST,
             id) AS n
      FROM chosen
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'id_menu', id_menu, 'name', name, 'description', description, 'section', section,
              'unit', unit, 'is_prepared', is_prepared, 'is_active', is_active, 'price', price, 'cost', cost, 'stock', stock, 'locked', locked,
              'on_sale', on_sale, 'reasons', pg_catalog.to_jsonb(reasons), 'barcode', barcode) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM chosen),
    'costs_seen', v_costs)
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer, boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_menu_products(bigint, text, text, boolean, text, integer, boolean) TO authenticated;

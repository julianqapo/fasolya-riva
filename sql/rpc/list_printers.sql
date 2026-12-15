-- list_printers(p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Printers table (TABLE READ RULE): every printer the business named (PRINTER RULE), with its paper and the menu
--            sections it prints, sorted, counted and paged here, 50 a page; and the sections no printer prints, so the page
--            can warn that their tickets print nowhere. Every staff member reads it; changing it needs manage_printers
--            (set_printer, remove_printer, set_menu_printer, remove_menu_printer). The printers the shop computer finds come
--            from the local server, not from here; the page puts the two together by hardware_id.
-- INPUTS:    p_sort        the column: 'name' or 'sections' (how many sections it prints)
--            p_descending  true = the last letter or the most sections first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, hardware_id, name, paper_mm, prints_bills (0241, BILL PRINT RULE), sections: [{id, id_menu, name}]}], "total": every printer,
--             "unprinted": [{id, name}] the sections still in use that no printer prints, "print_cancelled": the business's
--             "Print cancelled dishes" switch (0337, CANCEL TICKET RULE: on unless a printer has it off; no printer: on)}
--            sections[].id is the menu_printer row (what remove_menu_printer takes); names are the section's jsonb
-- TABLES:    printer, menu_printer, menu (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login); a known sort and an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Printers (shared/services/supabase/printers.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_printers(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('name', 'sections') OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (   -- one row per printer, with the sections still in use that it prints (none yet: an empty list)
    SELECT p.id, p.hardware_id, p.name, p.paper_mm, p.prints_bills,
           COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', mp.id, 'id_menu', mp.id_menu, 'name', m.name) ORDER BY m.id)
             FILTER (WHERE m.id IS NOT NULL), '[]'::jsonb) AS sections,
           pg_catalog.count(m.id) AS n_sections
      FROM public.printer p
      LEFT JOIN public.menu_printer mp ON mp.id_business = p.id_business AND mp.id_printer = p.id
      LEFT JOIN public.menu m ON m.id_business = mp.id_business AND m.id = mp.id_menu AND NOT m.is_deleted
     WHERE p.id_business = l.o_id_business
     GROUP BY p.id_business, p.id
  ), ranked AS (   -- the chosen column, then the name, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'sections' THEN n_sections END ASC,
             CASE WHEN p_descending AND p_sort = 'sections' THEN n_sections END DESC,
             CASE WHEN p_descending AND p_sort = 'name' THEN pg_catalog.lower(name) END DESC,
             pg_catalog.lower(name)) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'hardware_id', hardware_id, 'name', name,
                'paper_mm', paper_mm, 'prints_bills', prints_bills, 'sections', sections) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    -- the business's one "Print cancelled dishes" switch (CANCEL TICKET RULE, 0337): on unless a printer has it off; no printer yet: on
    'print_cancelled', COALESCE((SELECT pg_catalog.bool_and(p.print_cancelled) FROM public.printer p WHERE p.id_business = l.o_id_business), true),
    'unprinted', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', m.id, 'name', m.name) ORDER BY m.id)
              FROM public.menu m WHERE m.id_business = l.o_id_business AND NOT m.is_deleted
               AND NOT EXISTS (SELECT 1 FROM public.menu_printer p WHERE p.id_business = m.id_business AND p.id_menu = m.id)), '[]'::jsonb))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_printers(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_printers(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_printers(text, boolean, integer) TO authenticated;

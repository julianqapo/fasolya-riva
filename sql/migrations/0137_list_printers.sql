-- 0137_list_printers
--
-- RUNS ON: both
-- WHAT:    New list_printers: the Printers table (each printer the business set, with the sections it prints), sorted,
--          counted and paged in the database, 50 a page (TABLE READ RULE), and the sections no printer prints.
-- WHY:     Owner's decisions, 2026-11-27: Printers as designed in parked/apple-design/studio.html is a table of printers
--          beside the sections the chosen one prints, and warns when a section prints nowhere; every table sorts, loads
--          50 at a time and says how many are loaded of how many (CLAUDE.md STRICT SCREEN RULES 18). Example: Desserts was
--          added to the menu after the printers were set; nothing told the owner, and its dishes were never cooked.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_printers.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_printers.sql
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

  WITH shown AS (   -- one row per printer, with the sections still in use that it prints
    SELECT p.printer_name::text AS printer_name,
           pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_menu', p.id_menu, 'name', m.name) ORDER BY m.id) AS sections,
           pg_catalog.count(*) AS n_sections
      FROM public.menu_printer p
      JOIN public.menu m ON m.id_business = p.id_business AND m.id = p.id_menu AND NOT m.is_deleted
     WHERE p.id_business = l.o_id_business
     GROUP BY p.printer_name
  ), ranked AS (   -- the chosen column, then the name, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'sections' THEN n_sections END ASC,
             CASE WHEN p_descending AND p_sort = 'sections' THEN n_sections END DESC,
             CASE WHEN p_descending AND p_sort = 'name' THEN printer_name END DESC,
             printer_name) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('printer_name', printer_name, 'sections', sections) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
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

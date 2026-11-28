-- list_customers(p_filter text, p_search text, p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Customers table (TABLE READ RULE): the business's own customers (removed ones left out), filtered, sorted,
--            searched, counted and paged here, 50 a page, with what each one owes. Read by the same people the customer
--            list's read policy lets in (DEBT CUSTOMER READ RULE: the owner, take_payment, manage_customers, corrections).
-- INPUTS:    p_filter      'all', 'owe' (owes something) or 'off' (switched off: may not buy on credit)
--            p_search      part of the name or the phone (may be empty; at most 100 characters)
--            p_sort        the column: 'name', 'phone', 'note' or 'debt'
--            p_descending  true = the largest debt or last letter first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, phone, note, debt, is_active}], "total": rows matching filter and search,
--             "counts": {all, owe, off} (search applied, filter not), "owed": what every matching customer owes together}
--            debt and owed in the base currency
-- TABLES:    business_customer (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner, take_payment, manage_customers or corrections (NO_PERMISSION, DEBT CUSTOMER READ
--            RULE); a known filter and sort, a search of at most 100 characters, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Customers (shared/services/supabase/customers.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_customers(p_filter text, p_search text, p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_pat text; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  -- the same people business_customer's read policy lets in (DEBT CUSTOMER READ RULE)
  IF NOT (public.fn_has_permission(l.o_id_business, l.o_id_staff, 'take_payment')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'manage_customers')
       OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections')) THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'permission take_payment, manage_customers or corrections needed to read customers', 'staff', l.o_id_staff);
  END IF;
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'owe', 'off') OR p_sort IS NULL OR p_sort NOT IN ('name', 'phone', 'note', 'debt')
     OR p_descending IS NULL OR pg_catalog.char_length(COALESCE(p_search, '')) > 100 OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter and sort, a search of at most 100 characters, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  -- the typed text matches anywhere in the name or the phone; % and _ in it are plain characters
  IF pg_catalog.btrim(COALESCE(p_search, '')) <> '' THEN
    v_pat := '%' || pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(pg_catalog.btrim(p_search), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  END IF;

  WITH found AS (
    SELECT c.id, c.name, c.phone_number AS phone, c.note, c.debt, c.is_active
      FROM public.business_customer c
     WHERE c.id_business = l.o_id_business AND NOT c.is_deleted
       AND (v_pat IS NULL OR c.name ILIKE v_pat OR c.phone_number ILIKE v_pat)
  ), shown AS (
    SELECT * FROM found WHERE p_filter = 'all' OR (p_filter = 'owe' AND debt > 0) OR (p_filter = 'off' AND NOT is_active)
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; empty values always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'name' THEN name WHEN 'phone' THEN phone WHEN 'note' THEN NULLIF(note, '') END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'name' THEN name WHEN 'phone' THEN phone WHEN 'note' THEN NULLIF(note, '') END END DESC NULLS LAST,
             CASE WHEN NOT p_descending AND p_sort = 'debt' THEN debt END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'debt' THEN debt END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'phone', phone, 'note', note, 'debt', debt,
              'is_active', is_active) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM found),
              'owe', (SELECT pg_catalog.count(*) FROM found WHERE debt > 0), 'off', (SELECT pg_catalog.count(*) FROM found WHERE NOT is_active)),
    'owed', (SELECT COALESCE(pg_catalog.sum(debt), 0) FROM found))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_customers(text, text, text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_customers(text, text, text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_customers(text, text, text, boolean, integer) TO authenticated;

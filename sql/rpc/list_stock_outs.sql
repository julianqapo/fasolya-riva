-- list_stock_outs(p_id_product bigint, p_offset integer)
--   RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The stock taken out of one product's batches (damaged, expired, used, returned to the supplier), newest
--            first, 50 a page, counted here (TABLE READ RULE), each saying whether it was cancelled. Sales and the rows
--            that cancel one are left out. Why: the Inventory page read every one of them at once (2026-12-11). Example: a
--            bakery records the flour it uses every day (product_finish_movement.type 'consumed'); after a few years 3,000
--            rows did not come in one 10-second read, and Flour never opened.
-- INPUTS:    p_id_product  the stock product picked on Inventory
--            p_offset      how many the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, id_product_finish, type, quantity, note, cancelled, created_at}], "total": all of them}
--            quantity as saved (below 0: taken out of the batch); cancelled = a later row cancels it (cancel_movement)
-- TABLES:    product, product_finish, product_finish_movement (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login); the product in this business (NOT_FOUND); an offset of 0 to 100,000
--            (INVALID_VALUE)
-- CALLED BY: staff app: Inventory (shared/services/supabase/inventory.ts, product)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business from the login, never
--            from inputs (RPC ONLY RULE). Any active staff member, as the movement table's own read policy lets every staff
--            member read it. Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, NOT_FOUND, INVALID_VALUE

CREATE FUNCTION public.list_stock_outs(p_id_product bigint, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 100,000', NULL, NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.product WHERE id_business = l.o_id_business AND id = p_id_product) THEN
    PERFORM public.fn_raise('NOT_FOUND', pg_catalog.format('product %s not found', p_id_product), 'product', p_id_product);
  END IF;

  WITH outs AS (   -- every stock out of the product's batches; sales and the rows that cancel one left out
    SELECT m.id, m.id_product_finish, m.type, m.quantity, m.note, m.created_at
      FROM public.product_finish_movement m
      JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
     WHERE m.id_business = l.o_id_business AND f.id_product = p_id_product
       AND m.type <> 'sold' AND m.id_reversed_movement IS NULL
  ), page AS (   -- newest first, then id, so two pages never share or skip a row
    SELECT * FROM outs ORDER BY created_at DESC, id DESC OFFSET p_offset LIMIT 50
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'id_product_finish', p.id_product_finish,
              'type', p.type, 'quantity', p.quantity, 'note', p.note, 'created_at', p.created_at,
              'cancelled', EXISTS (SELECT 1 FROM public.product_finish_movement r
                                    WHERE r.id_business = l.o_id_business AND r.id_reversed_movement = p.id))
              ORDER BY p.created_at DESC, p.id DESC) FROM page p), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM outs))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_stock_outs(bigint, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_stock_outs(bigint, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_stock_outs(bigint, integer) TO authenticated;

-- list_currencies(p_sort text, p_descending boolean, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   The Settings page's currency table (TABLE READ RULE): the business's currencies with each one's rate to the base,
--            sorted, counted and paged here, 50 a page. Every staff member reads them, as the currency and exchange_rate
--            read policies allow; only the owner changes them (add_currency, update_currency, set_exchange_rate).
-- INPUTS:    p_sort        the column: 'code', 'symbol', 'decimals' or 'rate'
--            p_descending  true = the last letter or the largest first
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, code, symbol, decimal_places, is_base, is_active, rate}], "total": every currency}
--            rate: base major units for 1 of the currency; null for the base and for a currency with no rate yet
-- TABLES:    currency, exchange_rate (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login (fn_staff_login); a known sort and an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Settings (shared/services/supabase/settings.ts, page)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.list_currencies(p_sort text, p_descending boolean, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL);
  IF p_sort IS NULL OR p_sort NOT IN ('code', 'symbol', 'decimals', 'rate') OR p_descending IS NULL
     OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known sort and an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH shown AS (
    SELECT c.id, c.code::text AS code, c.symbol::text AS symbol, c.decimal_places, c.is_base, c.is_active,
           CASE WHEN NOT c.is_base THEN (SELECT r.rate FROM public.exchange_rate r
                                          WHERE r.id_business = c.id_business AND r.id_currency_from = c.id
                                            AND r.id_currency_to = (SELECT b.id FROM public.currency b WHERE b.id_business = c.id_business AND b.is_base)) END AS rate
      FROM public.currency c
     WHERE c.id_business = l.o_id_business
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row; no rate always last
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'code' THEN code WHEN 'symbol' THEN symbol END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'code' THEN code WHEN 'symbol' THEN symbol END END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'decimals' THEN decimal_places::numeric WHEN 'rate' THEN rate END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'decimals' THEN decimal_places::numeric WHEN 'rate' THEN rate END END DESC NULLS LAST,
             id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'code', code, 'symbol', symbol, 'decimal_places', decimal_places,
              'is_base', is_base, 'is_active', is_active, 'rate', rate) ORDER BY n) FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_currencies(text, boolean, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_currencies(text, boolean, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_currencies(text, boolean, integer) TO authenticated;

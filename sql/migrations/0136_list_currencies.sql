-- 0136_list_currencies
--
-- RUNS ON: both
-- WHAT:    New list_currencies: the Settings page's currency table (each currency with its rate to the base), sorted,
--          counted and paged in the database, 50 a page (TABLE READ RULE).
-- WHY:     Owner's decisions, 2026-11-27: Settings as designed in parked/apple-design/studio.html shows the currencies as a
--          table, and every table sorts by any column, loads 50 at a time and says how many are loaded of how many, with
--          the database sorting (CLAUDE.md STRICT SCREEN RULES 18). Example: a sort by rate done on the screen would need
--          every rate read and matched to its currency there.
-- SAFE:    A new read function; no table changes, nothing to repair.
-- MATCHES: sql/rpc/list_currencies.sql; sql/RULES.md TABLE READ RULE

-- sql/rpc/list_currencies.sql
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

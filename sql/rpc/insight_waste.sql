-- insight_waste(p_from timestamptz, p_sort text, p_descending boolean, p_language text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Waste (0355): what was thrown away since p_from, per product: broken, lost or spilled ('damaged',
--            a wasted order line included) and expired or thrown out ('write_off'), and what it cost, each unit at its
--            own batch's cost in the base currency. A mistake undone (a reversal) counts on the day it was undone, as a
--            refund does on Reports (REFUND DAY RULE). Returns to the supplier are not waste: the supplier pays them back.
--            Counted, sorted and paged here, 50 a page (TABLE READ RULE).
--            Why: an owner sees the money in the bin, not only the units. Example: 3 kg of meat thrown out costs more
--            than 40 broken eggs; sorted by cost, the meat is first.
-- INPUTS:    p_from        the start of the period the person picked (Today, 7 days, This month, This year)
--            p_sort        'name', 'damaged', 'expired', 'quantity' or 'cost'
--            p_descending  true = the largest or last letter first
--            p_language    the language names are sorted in: 'en', 'ar', 'syr' or 'ku'
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, unit, damaged, expired, quantity, cost}], "total": products with waste,
--            "cost": the period's whole waste, "damaged_cost", "expired_cost"}, costs in the base currency
-- TABLES:    product, product_finish, product_finish_movement (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); a time, a known sort
--            and language, a direction, an offset of 0 to 100,000 (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, waste)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.insight_waste(p_from timestamptz, p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_from IS NULL OR p_sort IS NULL OR p_sort NOT IN ('name', 'damaged', 'expired', 'quantity', 'cost') OR p_descending IS NULL
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a time, a known sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH mv AS (
    SELECT f.id_product, m.type, m.quantity, pg_catalog.round(m.quantity * f.cost_base, 3) AS cost
      FROM public.product_finish_movement m
      JOIN public.product_finish f ON f.id_business = m.id_business AND f.id = m.id_product_finish
     WHERE m.id_business = l.o_id_business AND m.type IN ('damaged', 'write_off') AND m.created_at >= p_from
  ), per AS (
    SELECT mv.id_product,
           pg_catalog.sum(mv.quantity) FILTER (WHERE mv.type = 'damaged') AS damaged,
           pg_catalog.sum(mv.quantity) FILTER (WHERE mv.type = 'write_off') AS expired,
           pg_catalog.sum(mv.quantity) AS quantity, pg_catalog.sum(mv.cost) AS cost,
           pg_catalog.sum(mv.cost) FILTER (WHERE mv.type = 'damaged') AS damaged_cost,
           pg_catalog.sum(mv.cost) FILTER (WHERE mv.type = 'write_off') AS expired_cost
      FROM mv GROUP BY mv.id_product
  ), shown AS (    -- a product whose waste was all undone in the period is not shown
    SELECT p.id, p.name, p.unit, COALESCE(x.damaged, 0) AS damaged, COALESCE(x.expired, 0) AS expired, x.quantity, x.cost,
           x.damaged_cost, x.expired_cost,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort
      FROM per x JOIN public.product p ON p.id_business = l.o_id_business AND p.id = x.id_product
     WHERE x.quantity <> 0
  ), ranked AS (
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'damaged' THEN s.damaged WHEN 'expired' THEN s.expired
               WHEN 'quantity' THEN s.quantity WHEN 'cost' THEN s.cost END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'damaged' THEN s.damaged WHEN 'expired' THEN s.expired
               WHEN 'quantity' THEN s.quantity WHEN 'cost' THEN s.cost END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit,
              'damaged', damaged, 'expired', expired, 'quantity', quantity, 'cost', cost) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'cost', (SELECT COALESCE(pg_catalog.sum(cost), 0) FROM per),
    'damaged_cost', (SELECT COALESCE(pg_catalog.sum(damaged_cost), 0) FROM per),
    'expired_cost', (SELECT COALESCE(pg_catalog.sum(expired_cost), 0) FROM per))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_waste(timestamptz, text, boolean, text, integer) TO authenticated;

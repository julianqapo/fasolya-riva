-- insight_suppliers(p_filter text, p_sort text, p_descending boolean, p_language text, p_offset integer) RETURNS jsonb
--
-- RUNS ON:   both
-- PURPOSE:   Insights → Suppliers (0355): every product the business bought, with where to buy it now. For each product:
--            every supplier's latest price for one unit (the latest batch bought from them in the last 365 days), the
--            cheapest of the suppliers still in use, the price paid last time and to whom, what one unit and the last 30
--            days would have saved at the cheapest price, and the biggest silent price rise: a supplier whose latest price
--            for it is above the one before it from the same supplier.
--            Every price is for one unit of the product's own unit, in the base currency at the invoice's rate
--            (product_finish.cost_base, BATCH TOTAL RULE), so a crate of 24 and a box of 12 compare fairly, and a price
--            paid in dollars compares with one paid in dinars. Production batches (made in-house) are not bought.
--            Counted, sorted and paged here, 50 a page (TABLE READ RULE).
--            Why: with 100 products and 20 suppliers nobody can see by hand who is cheapest for each one, or that one
--            supplier raised a price. Example: Pepsi bought at 500 a can from Al-Noor, 450 from Baghdad Drinks; the
--            row says buy it from Baghdad Drinks, 50 less a can, 6,000 less on last month's 120 cans; and Al-Noor's
--            price went from 450 to 500 (+11%).
-- INPUTS:    p_filter      'all', 'cheaper' (another supplier is cheaper than the last one paid) or 'raised' (a rise)
--            p_sort        'name', 'last', 'cheapest', 'saving', 'saving_month' or 'rise'
--            p_descending  true = the largest or last letter first
--            p_language    the language names are sorted in: 'en', 'ar', 'syr' or 'ku'
--            p_offset      how many rows the screen already has (0 for the first page)
-- OUTPUT:    {"rows": [{id, name, unit, last: {id_supplier, supplier, price, at}, cheapest: {id_supplier, supplier, price,
--             at}, saving, saving_month, rise: {id_supplier, supplier, before, price, percent, at} or null,
--             offers: [{id_supplier, supplier, price, at}] cheapest first}], "total": rows in the filter,
--             "counts": {all, cheaper, raised}, "saving_month": the 30-day saving of every product}
--            saving = last price − cheapest (0 when the last was the cheapest); saving_month = what the units bought in
--            the last 30 days would have cost less at the cheapest price; percent is 0.1 = 10%
-- TABLES:    product, product_finish, invoice, supplier (read)
-- LOCKS:     none of its own (a read); fn_staff_login takes the business lock and the caller's staff row FOR SHARE
-- CHECKS:    a staff login with the owner or advanced_reports (ADVANCED REPORTS RULE: the page shows costs, profit and
--            sales, NO_PERMISSION); a known filter, sort and language, a direction, an offset of 0 to 100,000
--            (INVALID_VALUE)
-- CALLED BY: staff app: Insights (shared/services/supabase/insights.ts, suppliers)
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the
--            login, never from inputs (RPC ONLY RULE). Writes nothing, so it has no Log row (P10 reads-only list).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, INVALID_VALUE

CREATE FUNCTION public.insight_suppliers(p_filter text, p_sort text, p_descending boolean, p_language text, p_offset integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('advanced_reports');   -- the owner, or staff with Advanced reports
  IF p_filter IS NULL OR p_filter NOT IN ('all', 'cheaper', 'raised') OR p_sort IS NULL
     OR p_sort NOT IN ('name', 'last', 'cheapest', 'saving', 'saving_month', 'rise') OR p_descending IS NULL
     OR p_language IS NULL OR p_language NOT IN ('en', 'ar', 'syr', 'ku') OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known filter, sort and language, a direction, an offset of 0 to 100,000', NULL, NULL);
  END IF;

  WITH buys AS (   -- every batch bought on an invoice in the last 365 days, newest first per product and supplier
    SELECT f.id, f.id_product, i.id_supplier, f.cost_base AS price, f.quantity, f.created_at AS at,
           pg_catalog.row_number() OVER (PARTITION BY f.id_product, i.id_supplier ORDER BY f.created_at DESC, f.id DESC) AS k,
           pg_catalog.row_number() OVER (PARTITION BY f.id_product ORDER BY f.created_at DESC, f.id DESC) AS k_all
      FROM public.product_finish f
      JOIN public.invoice i ON i.id_business = f.id_business AND i.id = f.id_invoice
     WHERE f.id_business = l.o_id_business AND f.id_invoice IS NOT NULL AND f.created_at >= pg_catalog.now() - interval '365 days'
  ), offer AS (    -- each supplier's latest price, and the one before it from the same supplier
    SELECT b.id_product, b.id_supplier, s.name AS supplier, b.price, b.at, (s.is_active AND NOT s.is_deleted) AS in_use,
           (SELECT b2.price FROM buys b2 WHERE b2.id_product = b.id_product AND b2.id_supplier = b.id_supplier AND b2.k = 2) AS before
      FROM buys b JOIN public.supplier s ON s.id_business = l.o_id_business AND s.id = b.id_supplier
     WHERE b.k = 1
  ), per AS (
    SELECT p.id, p.name, p.unit,
           COALESCE(NULLIF(p.name ->> p_language, ''), NULLIF(p.name ->> 'ar', ''), NULLIF(p.name ->> 'en', ''),
                    NULLIF(p.name ->> 'syr', ''), p.name ->> 'ku') AS name_sort,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', b.id_supplier, 'supplier', s.name, 'price', b.price, 'at', b.at)
              FROM buys b JOIN public.supplier s ON s.id_business = l.o_id_business AND s.id = b.id_supplier
             WHERE b.id_product = p.id AND b.k_all = 1) AS last,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'price', o.price, 'at', o.at)
              FROM offer o WHERE o.id_product = p.id AND o.in_use ORDER BY o.price, o.at DESC, o.id_supplier LIMIT 1) AS cheapest,
           (SELECT pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'before', o.before, 'price', o.price,
                     'percent', pg_catalog.round((o.price - o.before) / o.before, 4), 'at', o.at)
              FROM offer o WHERE o.id_product = p.id AND o.before > 0 AND o.price > o.before
             ORDER BY (o.price - o.before) / o.before DESC, o.at DESC, o.id_supplier LIMIT 1) AS rise,
           (SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_supplier', o.id_supplier, 'supplier', o.supplier, 'price', o.price,
                     'at', o.at, 'in_use', o.in_use) ORDER BY o.price, o.at DESC, o.id_supplier)
              FROM offer o WHERE o.id_product = p.id) AS offers
      FROM public.product p
     WHERE p.id_business = l.o_id_business AND NOT p.is_deleted
       AND EXISTS (SELECT 1 FROM buys b WHERE b.id_product = p.id)
  ), shown_all AS (
    SELECT x.*,
           GREATEST(0, (x.last ->> 'price')::numeric - (x.cheapest ->> 'price')::numeric) AS saving,
           COALESCE((SELECT pg_catalog.sum(pg_catalog.round(b.quantity * GREATEST(0, b.price - (x.cheapest ->> 'price')::numeric), 3))
                       FROM buys b WHERE b.id_product = x.id AND b.at >= pg_catalog.now() - interval '30 days'), 0) AS saving_month,
           (x.rise ->> 'percent')::numeric AS rise_sort
      FROM per x
  ), shown AS (
    SELECT * FROM shown_all
     WHERE p_filter = 'all' OR (p_filter = 'cheaper' AND saving > 0) OR (p_filter = 'raised' AND rise IS NOT NULL)
  ), ranked AS (
    SELECT s.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending AND p_sort = 'name' THEN s.name_sort END ASC NULLS LAST,
             CASE WHEN p_descending AND p_sort = 'name' THEN s.name_sort END DESC NULLS LAST,
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'last' THEN (s.last ->> 'price')::numeric
               WHEN 'cheapest' THEN (s.cheapest ->> 'price')::numeric WHEN 'saving' THEN s.saving
               WHEN 'saving_month' THEN s.saving_month WHEN 'rise' THEN s.rise_sort END END ASC NULLS LAST,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'last' THEN (s.last ->> 'price')::numeric
               WHEN 'cheapest' THEN (s.cheapest ->> 'price')::numeric WHEN 'saving' THEN s.saving
               WHEN 'saving_month' THEN s.saving_month WHEN 'rise' THEN s.rise_sort END END DESC NULLS LAST,
             s.id) AS n
      FROM shown s
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'name', name, 'unit', unit, 'last', last,
              'cheapest', cheapest, 'saving', saving, 'saving_month', saving_month, 'rise', rise, 'offers', offers) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown),
    'counts', pg_catalog.jsonb_build_object('all', (SELECT pg_catalog.count(*) FROM shown_all),
              'cheaper', (SELECT pg_catalog.count(*) FROM shown_all WHERE saving > 0),
              'raised', (SELECT pg_catalog.count(*) FROM shown_all WHERE rise IS NOT NULL)),
    'saving_month', (SELECT COALESCE(pg_catalog.sum(saving_month), 0) FROM shown_all))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.insight_suppliers(text, text, boolean, text, integer) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.insight_suppliers(text, text, boolean, text, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.insight_suppliers(text, text, boolean, text, integer) TO authenticated;

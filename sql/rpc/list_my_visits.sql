-- list_my_visits(p_offset integer, p_status text DEFAULT 'all', p_from date DEFAULT NULL, p_to date DEFAULT NULL) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The customer app's History: every closed bill the customer was on, newest first, with its place, when it
--            closed, how they ordered (at a table, takeaway, delivery), each dish with its price, and the total (owner,
--            2026-11-27: "a page for history, so they can see the places they visited and what they have ordered"). A bill
--            counts when the customer sat at it (join_table), ordered on it from the app (reservation_order.id_customer),
--            or it is their app takeaway or delivery (customer_order_tracking). Only this account's (since it was opened,
--            0082), never another customer's. 20 a page.
-- INPUTS:    p_offset  how many visits to skip (0 for the first page; 0 to 10,000)
--            p_status  'all', 'unpaid' (a debt put on this customer still owed on the bill) or 'paid' (none); a debt on
--                      someone else who shared the table never makes it unpaid for this customer (owner, 2026-12-13, 0312)
--            p_from,
--            p_to      the first and last day the bill closed, in that business's time zone; NULL = no limit
-- OUTPUT:    {"visits": [{id_business, slug, name, currency, id_reservation, closed_at, order_type, place, final_total,
--             lines: [{product, quantity, price}], my_debt, my_owed}], "has_more": bool}. my_debt: the debts put on this
--            customer on that bill (DEBT CONFIRMATION RULE: not the ones they denied, and not reversed/moved debts: 0432), my_owed: what of it is still owed
--            (BILL DEBT RULE). Never another guest's debt (owner, 2026-12-13: "dishes, total, own debt").
-- TABLES:    join_table, reservation, reservation_order, customer_order_tracking, product, place, business, currency,
--            debt_confirmation, reservation_transaction (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login (fn_customer_login); an offset of 0 to 10,000, a known status, days in order (INVALID_VALUE)
-- CALLED BY: customer app, History
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = ''; the customer is auth.uid(), never
--            an input (CUSTOMER FROM LOGIN RULE). Never costs or profit (price_buy, profit): only what the customer paid.
-- ERRORS:    NO_PERMISSION, CUSTOMER_INACTIVE, INVALID_VALUE

CREATE FUNCTION public.list_my_visits(p_offset integer, p_status text DEFAULT 'all', p_from date DEFAULT NULL, p_to date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_since timestamptz; v_out jsonb;
BEGIN
  v_me := public.fn_customer_login();
  IF COALESCE(p_offset, -1) NOT BETWEEN 0 AND 10000 OR p_status IS NULL OR p_status NOT IN ('all', 'paid', 'unpaid') OR p_from > p_to THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'an offset of 0 to 10,000, a known status, days in order', NULL, NULL);
  END IF;
  v_since := public.fn_rls_customer_since();

  WITH mine AS (   -- every bill this customer was on, once
    SELECT id_business, id_reservation FROM public.join_table WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.reservation_order WHERE id_customer = v_me AND created_at >= v_since
    UNION SELECT id_business, id_reservation FROM public.customer_order_tracking WHERE id_customer = v_me
  ), debts AS (   -- this customer's own debts on those bills, never another guest's
    SELECT t.id_business, t.id_reservation, SUM(t.amount_in_base_currency) AS my_debt,
           MAX(public.fn_bill_open_debt(t.id_business, t.id_reservation, t.id_business_customer)) AS my_owed
      FROM public.debt_confirmation d
      JOIN public.reservation_transaction t ON t.id_business = d.id_business AND t.id = d.id_reservation_transaction
     WHERE d.id_customer = v_me AND d.status <> 'denied' AND d.created_at >= v_since
       AND NOT EXISTS (SELECT 1 FROM public.reservation_transaction x
                        WHERE x.id_business = t.id_business AND x.id_reversed_transaction = t.id)
     GROUP BY t.id_business, t.id_reservation
  ), closed AS (
    SELECT r.*, COALESCE(x.my_debt, 0) AS my_debt, COALESCE(x.my_owed, 0) AS my_owed,
           pg_catalog.row_number() OVER (ORDER BY r.discharged_at DESC, r.id_business, r.id) AS n
      FROM mine m JOIN public.reservation r ON r.id_business = m.id_business AND r.id = m.id_reservation
      JOIN public.business bz ON bz.id = r.id_business
      LEFT JOIN debts x ON x.id_business = r.id_business AND x.id_reservation = r.id
     WHERE r.is_discharged AND r.created_at >= v_since
       AND (p_status = 'all' OR (p_status = 'unpaid') = (COALESCE(x.my_owed, 0) > 0))
       AND (p_from IS NULL OR r.discharged_at >= p_from::timestamp AT TIME ZONE bz.timezone)
       AND (p_to IS NULL OR r.discharged_at < (p_to + 1)::timestamp AT TIME ZONE bz.timezone)
  )
  SELECT pg_catalog.jsonb_build_object(
    'visits', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_business', b.id, 'slug', b.organization_slug, 'name', b.name,
       'currency', (SELECT pg_catalog.jsonb_build_object('code', c.code, 'symbol', c.symbol)
                      FROM public.currency c WHERE c.id_business = b.id AND c.is_base),
       'id_reservation', v.id, 'closed_at', v.discharged_at, 'order_type', v.order_type, 'final_total', v.final_total,
       'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = v.id_business AND pl.id = v.id_place),
       'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('product', p.name, 'quantity', x.q, 'price', x.price_sell))
          FROM (SELECT id_product, price_sell, SUM(quantity) q FROM public.reservation_order
                 WHERE id_business = v.id_business AND id_reservation = v.id AND NOT is_deleted GROUP BY id_product, price_sell) x
          JOIN public.product p ON p.id_business = v.id_business AND p.id = x.id_product), '[]'::jsonb),
       'my_debt', v.my_debt, 'my_owed', v.my_owed) ORDER BY v.n)
       FROM closed v JOIN public.business b ON b.id = v.id_business WHERE v.n > p_offset AND v.n <= p_offset + 20), '[]'::jsonb),
    'has_more', EXISTS (SELECT 1 FROM closed WHERE n > p_offset + 20))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_my_visits(integer, text, date, date) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_my_visits(integer, text, date, date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_my_visits(integer, text, date, date) TO authenticated;

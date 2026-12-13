-- 0311_history_closed_bills
--
-- RUNS ON: both
-- WHAT:    list_bill_history lists closed bills only, and unpaid means a debt still owed on it; it takes p_id_reservation
--          (last, DEFAULT NULL): one bill only, the one a customer's History QR code names.
-- WHY:     Owner, 2026-12-13: "it should show only the discharged reservations (that is why it is called history)", and
--          "the staff will have a button to scan the qr code and filter the view and only show that reservation". Example:
--          Lana shows her QR for last Friday's dinner; the cashier scans it and sees only that bill, with Lana's 12,000 debt.
-- SAFE:    A read; nothing saved changes. The inputs keep their places and the new one has a default, so a staff app on the
--          version before still lists the bills (Going back).
-- MATCHES: sql/rpc/list_bill_history.sql
DROP FUNCTION public.list_bill_history(date, date, text, numeric, numeric, bigint, text, bigint[], text, boolean, integer);

-- rpc/list_bill_history.sql
CREATE FUNCTION public.list_bill_history(p_from date, p_to date, p_status text, p_amount_from numeric, p_amount_to numeric,
  p_id_product bigint, p_name text, p_bills bigint[], p_sort text, p_descending boolean, p_offset integer,
  p_id_reservation bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_tz text; v_names boolean; v_name text := pg_catalog.lower(pg_catalog.btrim(p_name)); v_out jsonb;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login('view_reports');
  IF p_status IS NULL OR p_status NOT IN ('all', 'paid', 'unpaid') OR p_sort IS NULL OR p_sort NOT IN ('date', 'where', 'total')
     OR p_descending IS NULL OR COALESCE(p_offset, -1) NOT BETWEEN 0 AND 100000
     OR p_from > p_to OR p_amount_from < 0 OR p_amount_to < 0 OR p_amount_from > p_amount_to
     OR (p_name IS NOT NULL AND pg_catalog.char_length(v_name) NOT BETWEEN 1 AND 60)
     OR COALESCE(pg_catalog.cardinality(p_bills), 0) > 5000 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a known status and sort, ranges in order, a name of 1 to 60 letters, at most 5,000 bills, an offset of 0 to 100,000', NULL, NULL);
  END IF;
  SELECT timezone INTO v_tz FROM public.business WHERE id = l.o_id_business;
  -- the customers' names only for a login that may read the customer list (DEBT CUSTOMER READ RULE)
  v_names := l.o_is_admin OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'take_payment')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'manage_customers')
          OR public.fn_has_permission(l.o_id_business, l.o_id_staff, 'corrections');

  WITH bills AS (
    SELECT r.id, r.created_at AS opened_at, CASE WHEN r.is_discharged THEN COALESCE(r.discharged_at, r.updated_at) END AS closed_at,
           r.is_discharged, r.order_type, p.number AS place_number, p.characters AS place_characters, r.final_total,
           (SELECT COALESCE(SUM(CASE WHEN t.type = 'debt' THEN t.amount_in_base_currency ELSE -t.amount_in_base_currency END), 0)
              FROM public.reservation_transaction t
             WHERE t.id_business = r.id_business AND t.id_reservation = r.id AND t.type IN ('debt', 'debt_payment', 'debt_write_off')) AS owed,
           CASE WHEN v_names THEN COALESCE((SELECT pg_catalog.array_agg(DISTINCT c.name ORDER BY c.name)
                  FROM public.reservation_transaction t
                  JOIN public.business_customer c ON c.id_business = t.id_business AND c.id = t.id_business_customer
                 WHERE t.id_business = r.id_business AND t.id_reservation = r.id AND t.type = 'debt'), '{}') ELSE '{}' END AS debtors
      FROM public.reservation r
      LEFT JOIN public.place p ON p.id_business = r.id_business AND p.id = r.id_place
     WHERE r.id_business = l.o_id_business AND r.is_discharged
       AND (p_id_reservation IS NULL OR r.id = p_id_reservation)
       AND (p_from IS NULL OR r.created_at >= p_from::timestamp AT TIME ZONE v_tz)
       AND (p_to IS NULL OR r.created_at < (p_to + 1)::timestamp AT TIME ZONE v_tz)
       AND (p_amount_from IS NULL OR r.final_total >= p_amount_from)
       AND (p_amount_to IS NULL OR r.final_total <= p_amount_to)
       AND (p_id_product IS NULL OR EXISTS (SELECT 1 FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND o.id_product = p_id_product AND NOT o.is_deleted))
  ), shown AS (
    SELECT * FROM bills
     WHERE (p_status = 'all' OR (p_status = 'paid') = (owed <= 0))
       AND (v_name IS NULL OR id = ANY (COALESCE(p_bills, '{}'))
            OR EXISTS (SELECT 1 FROM pg_catalog.unnest(debtors) n WHERE pg_catalog.strpos(pg_catalog.lower(n), v_name) > 0))
  ), ranked AS (   -- the chosen column, then id, so two pages never share or skip a row
    SELECT shown.*, pg_catalog.row_number() OVER (ORDER BY
             CASE WHEN NOT p_descending THEN CASE p_sort WHEN 'where' THEN COALESCE(place_number, 0) WHEN 'total' THEN final_total END END ASC,
             CASE WHEN p_descending THEN CASE p_sort WHEN 'where' THEN COALESCE(place_number, 0) WHEN 'total' THEN final_total END END DESC,
             CASE WHEN NOT p_descending AND p_sort = 'date' THEN opened_at END ASC,
             CASE WHEN p_descending AND p_sort = 'date' THEN opened_at END DESC,
             CASE WHEN p_descending THEN id END DESC, id) AS n
      FROM shown
  )
  SELECT pg_catalog.jsonb_build_object(
    'rows', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', id, 'opened_at', opened_at, 'closed_at', closed_at,
              'is_closed', is_discharged, 'order_type', order_type, 'place_number', place_number, 'place_characters', place_characters,
              'final_total', final_total, 'owed', owed, 'debtors', pg_catalog.to_jsonb(debtors)) ORDER BY n)
              FROM ranked WHERE n > p_offset AND n <= p_offset + 50), '[]'::jsonb),
    'total', (SELECT pg_catalog.count(*) FROM shown))
  INTO v_out;
  RETURN v_out;
END
$$;
ALTER FUNCTION public.list_bill_history(date, date, text, numeric, numeric, bigint, text, bigint[], text, boolean, integer, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.list_bill_history(date, date, text, numeric, numeric, bigint, text, bigint[], text, boolean, integer, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_bill_history(date, date, text, numeric, numeric, bigint, text, bigint[], text, boolean, integer, bigint) TO authenticated;

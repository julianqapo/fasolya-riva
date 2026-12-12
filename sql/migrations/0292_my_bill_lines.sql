-- 0292_my_bill_lines
--
-- RUNS ON: cloud
-- WHAT:    get_my_bill says of each line whether the caller ordered it from their own phone ("mine"), keeping their lines
--          apart from the same dish ordered by others, and adds my_total: what the caller's own lines come to.
-- WHY:     Owner, 2026-12-12: the Bill tab gets an "Only mine" filter, so a guest who leaves early sees what they ordered
--          and what it comes to, without asking for the whole bill and stopping the table. Example: Sara ordered two grills
--          from her phone at table 4; "Only mine" shows the two grills and 30,000, while the table's total stays 52,000.
-- SAFE:    Same input; the output only gains keys (lines' "mine", my_total), so an app of the version before still reads it.
--          It reads the line's id_customer, set only on lines approved from the app (a dish the waiter typed in is nobody's),
--          and says only "mine" or not: never which other customer ordered a line. No table changes.
-- MATCHES: sql/rpc/get_my_bill.sql
-- TESTS:   sql_test/attack/90_my_bill_lines.sql

-- rpc/get_my_bill.sql
CREATE OR REPLACE FUNCTION public.get_my_bill(p_id_business bigint)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb; v_join bigint; v_bill bigint; v_since timestamptz;
BEGIN
  v_me := public.fn_customer_login();
  SELECT j.id, j.id_reservation, j.created_at INTO v_join, v_bill, v_since FROM public.join_table j
    JOIN public.reservation r ON r.id_business = j.id_business AND r.id = j.id_reservation AND NOT r.is_discharged
   WHERE j.id_business = p_id_business AND j.id_customer = v_me AND NOT j.is_discharged;
  IF v_bill IS NULL THEN RETURN NULL; END IF;
  RETURN (SELECT pg_catalog.jsonb_build_object('id_reservation', r.id, 'join_token', r.join_token, 'total', r.total, 'final_total', r.final_total,
           'paid', r.paid, 'place', (SELECT COALESCE(pl.characters, '') || pl.number FROM public.place pl WHERE pl.id_business = r.id_business AND pl.id = r.id_place),
           'since', v_since, 'bill_requested_at', r.bill_requested_at, 'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell, 'mine', x.mine) ORDER BY x.id_product, x.price_sell, x.mine) FROM (SELECT id_product, price_sell, COALESCE(id_customer = v_me, false) mine, SUM(quantity) q
             FROM public.reservation_order WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted
             GROUP BY id_product, price_sell, COALESCE(id_customer = v_me, false)) x), '[]'::jsonb),
           'my_total', (SELECT COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted AND o.id_customer = v_me))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;

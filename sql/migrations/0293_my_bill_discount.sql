-- 0293_my_bill_discount
--
-- RUNS ON: cloud
-- WHAT:    get_my_bill's my_total takes the caller's share of the bill's discount, in proportion to what they ordered:
--          my dishes × the bill after its discount ÷ the bill before it, rounded like every bill amount.
-- WHY:     Owner, 2026-12-12: "Only mine" must show the accurate amount to pay. 0292 gave the dishes' price before any
--          discount. Example: the bill is 18,000 with 5,000 off; Sara's own dishes are 16,500 of it, so she pays 11,917, not
--          16,500. A percentage off the bill comes out exactly as that percentage off her dishes (10% off: 14,850).
-- SAFE:    Same input and output keys; only my_total's value changes. No table changes.
-- MATCHES: sql/rpc/get_my_bill.sql
-- TESTS:   sql_test/attack/90_my_bill_lines.sql (MB07)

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
           -- my share of the bill's discount, in proportion to what I ordered (0293): 10% off the bill is 10% off mine; 5,000 off
           -- a table where my dishes are 30% of it takes 1,500 off mine
           'my_total', (SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) * r.final_total / r.total)
                                    ELSE COALESCE(SUM(pg_catalog.round(o.quantity * o.price_sell)), 0) END FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted AND o.id_customer = v_me))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;

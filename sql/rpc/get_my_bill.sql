-- get_my_bill(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   The bill the seated customer joined: its lines (combined per product, active only), discount, total, paid and the
--            join code for friends. Never costs or profit. Each line says whether the caller ordered it from their own phone
--            (mine), and my_total adds those up with my share of the bill's discount (in proportion to what I ordered, 0293), so
--            "Only mine" on the Bill shows each guest what they ordered and what it comes to (owner, 2026-12-12, 0292: a guest who leaves early knows what to pay without stopping the table). Only mine or
--            not: never who else ordered a line. A dish the waiter typed in has no customer, so it is never anyone's own.
-- INPUTS:    the business
-- OUTPUT:    {id_reservation, join_token, lines [{id_product, quantity, price, mine}], total, final_total, paid, my_total, place,
--            since, bill_requested_at, pay_online, pay_methods ['zaincash', 'qicard', 'fastpay': the ways switched on, 0299],
--            online [{id, amount, status, created_at, paid_at}], pay_amounts {pending, left, mine}} or NULL
--            pay_amounts (0339): what Pay online would charge now, worked out as start_online_payment does
--            (fn_bill_online_amounts): pending, anyone's payments on their way to this bill; left, what Pay full charges;
--            mine, what Pay mine charges. Why: the window worked them out on the phone without the others' pending
--            payments, so Ali read 40,000 and was charged 25,000.
--            place: the table's name ("5", "A12"); since: when the customer sat down; bill_requested_at: when they asked
--            for the bill (0147: the table page's title, "since 20:40", and "You asked for the bill at …")
-- TABLES:    join_table, reservation, reservation_order, product, place, business_payment_gateway, currency,
--            customer_online_payment, and through fn_bill_online_amounts business and reservation_transaction (read)
-- LOCKS:     none (a read)
-- CHECKS:    a customer login
-- CALLED BY: the customer app
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). Granted; the customer is auth.uid().
-- ERRORS:    NO_PERMISSION

CREATE FUNCTION public.get_my_bill(p_id_business bigint)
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
           'since', v_since, 'bill_requested_at', r.bill_requested_at,
           -- ONLINE PAYMENT GATEWAY RULE (0296, 0299): whether "Pay online" is offered (any provider switched on, the base currency the
           -- Iraqi dinar), and my own online payments on this bill, newest first
           'pay_online', EXISTS (SELECT 1 FROM public.business_payment_gateway g WHERE g.id_business = r.id_business AND g.provider IN ('zaincash', 'fastpay', 'qicard') AND g.is_enabled)
             AND EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = r.id_business AND c.is_base AND c.code = 'IQD'),
           -- the ways switched on (0299), the customer's choice in the Pay online window; none unless the base currency is the dinar
           'pay_methods', CASE WHEN EXISTS (SELECT 1 FROM public.currency c WHERE c.id_business = r.id_business AND c.is_base AND c.code = 'IQD')
             THEN COALESCE((SELECT pg_catalog.jsonb_agg(g.provider ORDER BY g.provider DESC) FROM public.business_payment_gateway g
                             WHERE g.id_business = r.id_business AND g.provider IN ('zaincash', 'fastpay', 'qicard') AND g.is_enabled), '[]'::jsonb)
             ELSE '[]'::jsonb END,
           -- what Pay online charges, worked out as start_online_payment does (fn_bill_online_amounts, 0339): {pending, left,
           -- mine}, so the window shows what is pending and exactly what each choice will charge
           'pay_amounts', public.fn_bill_online_amounts(r.id_business, r.id, v_me),
           'online', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'status', p.status,
             'created_at', p.created_at, 'paid_at', p.paid_at) ORDER BY p.created_at DESC) FROM public.customer_online_payment p
             WHERE p.id_business = r.id_business AND p.id_reservation = r.id AND p.id_customer = v_me), '[]'::jsonb),
           'lines', COALESCE((SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id_product', x.id_product, 'quantity', x.q,
             'price', x.price_sell, 'mine', x.mine) ORDER BY x.id_product, x.price_sell, x.mine) FROM (SELECT id_product, price_sell, COALESCE(id_customer = v_me, false) mine, SUM(quantity) q
             FROM public.reservation_order WHERE id_business = r.id_business AND id_reservation = r.id AND NOT is_deleted
             GROUP BY id_product, price_sell, COALESCE(id_customer = v_me, false)) x), '[]'::jsonb),
           -- my share of the bill's discount, in proportion to what I ordered (0293): 10% off the bill is 10% off mine; 5,000 off
           -- a table where my dishes are 30% of it takes 1,500 off mine. Exact (0342), to the database's 3 decimals: each dish was
           -- rounded to a whole number, so a $3.50 coffee and a $2.50 tea showed $7 of a $6 bill
           'my_total', (SELECT CASE WHEN r.total > 0 THEN pg_catalog.round(COALESCE(SUM(o.quantity * o.price_sell), 0) * r.final_total / r.total, 3)
                                    ELSE COALESCE(SUM(o.quantity * o.price_sell), 0) END FROM public.reservation_order o
             WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted AND o.id_customer = v_me))
            FROM public.reservation r WHERE r.id_business = p_id_business AND r.id = v_bill);
END
$$;
ALTER FUNCTION public.get_my_bill(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.get_my_bill(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_bill(bigint) TO authenticated;

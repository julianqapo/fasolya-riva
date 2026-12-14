-- 0321_late_online_debt_payment_cloud.sql
--
-- RUNS ON:  cloud
-- WHAT:     Corrections' "Paid online, not on a bill" names a debt's payment as one (ONLINE PAYMENT GATEWAY RULE points 10 and
--           12): fn_late_online_payments also gives id_business_customer and customer_name, the debt's customer, for a payment
--           of a debt that reached no row because less was still owed than it paid.
-- WHY:      owner, 2026-12-14 ("Build A"): it was shown like a bill's late payment, with the place of the bill the debt came from.
--           Example: Ahmed pays his 20,000 debt with ZainCash while his brother pays it in cash; Corrections said "ZainCash ·
--           Table 5", and the cashier found Saturday's bill closed and balanced. Now it says "Debt of Ahmed, already paid".
-- SAFE:     one function replaced; its output only gains two fields, which older apps ignore.
-- MATCHES:  sql/rpc/fn_late_online_payments.sql; sql/RULES.md ONLINE PAYMENT GATEWAY RULE point 10

-- rpc/fn_late_online_payments.sql
CREATE OR REPLACE FUNCTION public.fn_late_online_payments(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency,
           'provider', g.provider, 'paid_at', p.paid_at, 'id_reservation', p.id_reservation, 'order_type', r.order_type,
           'place_number', pl.number, 'nickname', c.nickname, 'id_business_customer', p.id_business_customer,
           'customer_name', bc.name) ORDER BY p.paid_at DESC, p.id DESC), '[]'::jsonb)
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
    JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
    JOIN public.reservation r ON r.id_business = p.id_business AND r.id = p.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
    LEFT JOIN public.customer c ON c.id = p.id_customer
    LEFT JOIN public.business_customer bc ON bc.id_business = p.id_business AND bc.id = p.id_business_customer
   WHERE p.id_business = p_id_business AND p.status = 'paid' AND p.id_reservation_transaction IS NULL
     AND (p.taken_at IS NOT NULL OR b.sync_type = 'cloud')
$$;
ALTER FUNCTION public.fn_late_online_payments(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_late_online_payments(bigint) FROM PUBLIC;

-- fn_late_online_payments(p_id_business bigint) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 10 (0303): the business's online payments that came after their bill was
--            closed, so they are on no bill: confirmed paid, with no bill row (id_reservation_transaction empty), not given
--            back yet. On a cloud business finish_online_payment leaves one so only when the bill was closed; on a hybrid
--            business only once its shop PC took it (taken_at) and found its bill closed or not there, so a payment the PC
--            has not looked at yet (the 20 seconds) is not listed. Newest first.
--            Why: the money is in the business's ZainCash, FastPay or Qi Card account but on no bill, and nobody saw it.
--            Example: the cashier closes table 4 with cash while Sara pays 18,000 IQD with ZainCash; Corrections lists her
--            18,000 under "Paid online, not on a bill" until someone gives it back.
-- INPUTS:    the business (from the caller's login)
-- OUTPUT:    [{"id", "amount", "id_currency", "provider", "paid_at", "id_reservation", "order_type", "place_number",
--            "nickname"}], [] when none; nickname is the customer's (empty once their account is deleted)
-- TABLES:    customer_online_payment, business, business_payment_gateway, reservation, place, customer (read)
-- LOCKS:     none (a read)
-- CHECKS:    none: its callers check the login
-- CALLED BY: list_late_online_payments, list_late_online_payments_server
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_late_online_payments(p_id_business bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency,
           'provider', g.provider, 'paid_at', p.paid_at, 'id_reservation', p.id_reservation, 'order_type', r.order_type,
           'place_number', pl.number, 'nickname', c.nickname) ORDER BY p.paid_at DESC, p.id DESC), '[]'::jsonb)
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
    JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
    JOIN public.reservation r ON r.id_business = p.id_business AND r.id = p.id_reservation
    LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
    LEFT JOIN public.customer c ON c.id = p.id_customer
   WHERE p.id_business = p_id_business AND p.status = 'paid' AND p.id_reservation_transaction IS NULL
     AND (p.taken_at IS NOT NULL OR b.sync_type = 'cloud')
$$;
ALTER FUNCTION public.fn_late_online_payments(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_late_online_payments(bigint) FROM PUBLIC;

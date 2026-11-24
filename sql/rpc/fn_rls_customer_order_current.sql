-- fn_rls_customer_order_current(p_id_business bigint, p_id_reservation bigint) RETURNS boolean
--
-- RUNS ON:   cloud only
-- PURPOSE:   For the customer read policies of deliveries (customer_order_tracking, order_status): true when the delivery's bill
--            was opened since the login's current customer account started, so an account opened again after "Delete my
--            account" never shows the old account's deliveries (ONE LOGIN TWO APPS RULE point 4, 0082). The tracking row has no
--            time of its own; its bill is opened when staff approve the order. SECURITY DEFINER because customers cannot read
--            bills; it answers only true or false, never a bill's values.
-- INPUTS:    the delivery's business and bill (from the row the policy checks)
-- OUTPUT:    true or false
-- TABLES:    reservation, customer (read)
-- LOCKS:     none
-- CHECKS:    none (a read helper; the policy also checks the row is the caller's)
-- CALLED BY: the read policies customer_order_tracking_customer_read, order_status_customer_read
-- ACCESS:    granted to logins (authenticated), like the other RLS helpers: a policy runs it as the reader. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_rls_customer_order_current(p_id_business bigint, p_id_reservation bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((SELECT r.created_at >= public.fn_rls_customer_since() FROM public.reservation r
                    WHERE r.id_business = p_id_business AND r.id = p_id_reservation), false)
$$;
ALTER FUNCTION public.fn_rls_customer_order_current(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_rls_customer_order_current(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_rls_customer_order_current(bigint, bigint) TO authenticated;

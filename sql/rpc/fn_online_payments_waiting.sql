-- fn_online_payments_waiting(p_id_business bigint) RETURNS integer
--
-- RUNS ON:   cloud only
-- PURPOSE:   ONLINE PAYMENT GATEWAY RULE point 11 (0307): how many of the business's online payments are still on their way to
--            a bill, so a move between the cloud and the shop PC waits for them: tries still on the provider's page (pending
--            and holding the bill, fn_online_payment_holds: the same time start_online_payment holds it for, 15 minutes once
--            the provider gave its page, 1 minute before, 0317), and, on a business on its shop
--            PC (hybrid), payments confirmed paid that the shop PC has not taken yet (taken_at empty; it looks every 20
--            seconds). A payment paid after its bill closed on a business on the cloud is not counted: it is on Corrections.
--            Why: a payment that finished in the middle of a move reached no bill. Example: Sara pays 18,000 IQD with ZainCash
--            while Riva moves back to the cloud; the shop PC, already locked, cannot put it on table 4's bill, and the cloud
--            then lists it as paid after the bill closed, although table 4 is still open.
-- INPUTS:    the business (from the caller's login)
-- OUTPUT:    the number of payments, 0 when none
-- TABLES:    customer_online_payment, business (read)
-- LOCKS:     none (a read): its callers hold the business lock, and start_online_payment takes it too, so no try begins while
--            they count
-- CHECKS:    none: its callers check the login
-- CALLED BY: get_sync_position, switch_step ('freeze_for_hybrid')
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    none

CREATE FUNCTION public.fn_online_payments_waiting(p_id_business bigint)
RETURNS integer
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT pg_catalog.count(*)::integer
    FROM public.customer_online_payment p
    JOIN public.business b ON b.id = p.id_business
   WHERE p.id_business = p_id_business
     AND ((p.status = 'pending' AND public.fn_online_payment_holds(p.provider_ref, p.created_at))
       OR (p.status = 'paid' AND p.taken_at IS NULL AND p.id_reservation_transaction IS NULL AND b.sync_type = 'hybrid'))
$$;
ALTER FUNCTION public.fn_online_payments_waiting(bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_online_payments_waiting(bigint) FROM PUBLIC;

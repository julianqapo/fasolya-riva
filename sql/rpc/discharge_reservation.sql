-- discharge_reservation(p_id_business bigint, p_id_reservation bigint) RETURNS void
--
-- RUNS ON:   both
-- PURPOSE:   The closing step itself: marks the bill closed and its active lines done. Called ONLY by
--            close_bill, which has already settled the bill; the database refuses to close an unsettled bill
--            anyway (NO CLOSE UNTIL SETTLED).
-- INPUTS:    the business and the bill (from close_bill)
-- OUTPUT:    nothing
-- TABLES:    reservation, reservation_order (update)
-- LOCKS:     none of its own: close_bill holds the bill FOR UPDATE
-- CHECKS:    none (fn_reservation_set_is_paid refuses an unsettled close)
-- CALLED BY: close_bill
-- ACCESS:    internal, never granted. SET search_path = ''. 
-- ERRORS:    BILL_UNPAID (by trigger)

CREATE FUNCTION public.discharge_reservation(p_id_business bigint, p_id_reservation bigint)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  UPDATE public.reservation SET is_discharged = true, discharged_at = pg_catalog.now(), updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id = p_id_reservation AND NOT is_discharged;
  UPDATE public.reservation_order SET is_done = true, updated_at = pg_catalog.now()
   WHERE id_business = p_id_business AND id_reservation = p_id_reservation AND NOT is_deleted AND NOT is_done;
END
$$;
ALTER FUNCTION public.discharge_reservation(bigint, bigint) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.discharge_reservation(bigint, bigint) FROM PUBLIC;

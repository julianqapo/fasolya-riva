-- fn_reservation_discount_guard() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  CLOSED BILL RULE in the table (DATABASE IS THE GATE RULE): a closed bill's discount is added, changed or
--           removed only by the two corrections that may change a closed bill, refund_bill and return_items, which turn
--           on app.bill_correction for that step. Every other write is refused, whichever function tries it.
--           Why: the balance check catches a discount that moves a closed bill's total, but not one that keeps it (a bill
--           at 0 stays at 0), so set_discount could rewrite a closed bill's discount.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_discount_guard BEFORE INSERT OR UPDATE OR DELETE ON reservation_discount FOR EACH ROW (skips
--           sync pushes: the local server's own copy of this trigger already checked them)
-- TABLES:   reservation (read)
-- LOCKS:    none of its own: every writer of a discount locks the bill first (set_discount, remove_discount, refund_bill,
--           return_items)
-- ERRORS:   BILL_CLOSED.

CREATE FUNCTION public.fn_reservation_discount_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_biz bigint := COALESCE(NEW.id_business, OLD.id_business); v_res bigint := COALESCE(NEW.id_reservation, OLD.id_reservation);
BEGIN
  IF (SELECT is_discharged FROM public.reservation WHERE id_business = v_biz AND id = v_res)
     AND COALESCE(pg_catalog.current_setting('app.bill_correction', true), '') <> 'on' THEN
    PERFORM public.fn_raise('BILL_CLOSED', pg_catalog.format('bill %s.%s is closed: its discount changes only through refund_bill or return_items',
      v_biz, v_res), 'reservation_discount', v_res);
  END IF;
  RETURN COALESCE(NEW, OLD);
END
$$;
ALTER FUNCTION public.fn_reservation_discount_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_discount_guard() FROM PUBLIC;

CREATE TRIGGER trg_reservation_discount_guard BEFORE INSERT OR UPDATE OR DELETE ON public.reservation_discount
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_discount_guard();

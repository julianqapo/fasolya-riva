-- fn_reservation_set_is_paid() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  The one writer of reservation.is_paid (PAID FLAG RULE): final_total − paid <= 0. And NO CLOSE
--           UNTIL SETTLED: a bill can only be closed when what was settled equals its final_total exactly.
-- KIND:     GUARD and COMPUTE
-- ATTACHED: trg_reservation_set_is_paid BEFORE INSERT OR UPDATE ON reservation FOR EACH ROW
-- TABLES:   none (the row itself)
-- LOCKS:    none (runs inside the row's own write)
-- ERRORS:   BILL_UNPAID.

CREATE FUNCTION public.fn_reservation_set_is_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_unpaid numeric := COALESCE(NEW.final_total, 0) - COALESCE(NEW.paid, 0);
BEGIN
  NEW.is_paid := v_unpaid <= 0;
  IF NEW.is_discharged AND (TG_OP = 'INSERT' OR NOT OLD.is_discharged) AND v_unpaid <> 0 THEN
    PERFORM public.fn_raise('BILL_UNPAID',
      pg_catalog.format('bill %s.%s cannot close: total %s, settled %s', NEW.id_business, NEW.id, NEW.final_total, NEW.paid),
      'reservation', NEW.id);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_set_is_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_set_is_paid() FROM PUBLIC;

CREATE TRIGGER trg_reservation_set_is_paid BEFORE INSERT OR UPDATE ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_set_is_paid();

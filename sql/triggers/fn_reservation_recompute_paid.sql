-- fn_reservation_recompute_paid() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Keeps reservation.paid = the bill's 'payment', 'refund', 'write_off' and 'debt' rows (base
--           currency, cancellations included). A debt payment does not change a bill's paid.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_transaction_paid AFTER INSERT ON reservation_transaction FOR EACH ROW (append-only)
-- TABLES:   reservation (lock, update), reservation_transaction (read)
-- LOCKS:    the bill row FOR UPDATE, then a new SUM
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_recompute_paid()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.type NOT IN ('payment', 'refund', 'write_off', 'debt') THEN
    RETURN NULL;
  END IF;
  PERFORM 1 FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id_reservation FOR UPDATE;
  UPDATE public.reservation
     SET paid = COALESCE((SELECT SUM(amount_in_base_currency) FROM public.reservation_transaction
                           WHERE id_business = NEW.id_business AND id_reservation = NEW.id_reservation
                             AND type IN ('payment', 'refund', 'write_off', 'debt')), 0),
         updated_at = pg_catalog.now()
   WHERE id_business = NEW.id_business AND id = NEW.id_reservation;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_recompute_paid() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_recompute_paid() FROM PUBLIC;

CREATE TRIGGER trg_reservation_transaction_paid AFTER INSERT ON public.reservation_transaction
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_recompute_paid();

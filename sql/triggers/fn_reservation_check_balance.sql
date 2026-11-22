-- fn_reservation_check_balance() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  CLOSED BILL BALANCE RULE, checked once at the end of the transaction (a correction passes
--           through unbalanced moments): a closed bill's paid equals its final_total, and no bill ends
--           an action with paid below 0.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_check_balance: CONSTRAINT TRIGGER AFTER INSERT OR UPDATE ON reservation,
--           DEFERRABLE INITIALLY DEFERRED, FOR EACH ROW
-- TABLES:   reservation (read)
-- LOCKS:    none (the transaction already holds the bill's lock)
-- ERRORS:   BILL_CLOSED, REFUND_TOO_BIG.

CREATE FUNCTION public.fn_reservation_check_balance()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r public.reservation%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.reservation WHERE id_business = NEW.id_business AND id = NEW.id;
  IF r.is_discharged AND r.paid <> r.final_total THEN
    PERFORM public.fn_raise('BILL_CLOSED',
      pg_catalog.format('closed bill %s.%s must stay balanced: total %s, paid %s', r.id_business, r.id, r.final_total, r.paid),
      'reservation', r.id);
  END IF;
  IF r.paid < 0 THEN
    PERFORM public.fn_raise('REFUND_TOO_BIG', pg_catalog.format('bill %s.%s: paid would be %s, below zero', r.id_business, r.id, r.paid),
      'reservation', r.id);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_check_balance() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_check_balance() FROM PUBLIC;

CREATE CONSTRAINT TRIGGER trg_reservation_check_balance AFTER INSERT OR UPDATE ON public.reservation
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_check_balance();

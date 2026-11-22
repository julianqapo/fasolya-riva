-- fn_reservation_discharge_joins() RETURNS trigger
--
-- RUNS ON:  cloud only
-- PURPOSE:  When a bill is saved closed on the cloud (close_bill in cloud mode, or the closed bill arriving by sync in
--           hybrid mode), runs fn_discharge_join_tables in the same transaction (BILL CLOSED CLEANUP RULE). ENABLE
--           ALWAYS, so it runs during a sync push too.
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_discharge_joins AFTER INSERT OR UPDATE ON reservation FOR EACH ROW, ENABLE ALWAYS (cloud only)
-- TABLES:   join_table, reservation_order_pending, chats (through fn_discharge_join_tables)
-- LOCKS:    those of fn_discharge_join_tables
-- ERRORS:   none.

CREATE FUNCTION public.fn_reservation_discharge_joins()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.is_discharged AND (TG_OP = 'INSERT' OR NOT OLD.is_discharged) THEN
    PERFORM public.fn_discharge_join_tables(NEW.id_business, NEW.id);
  END IF;
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_discharge_joins() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_discharge_joins() FROM PUBLIC;

CREATE TRIGGER trg_reservation_discharge_joins AFTER INSERT OR UPDATE ON public.reservation
  FOR EACH ROW EXECUTE FUNCTION public.fn_reservation_discharge_joins();
ALTER TABLE public.reservation ENABLE ALWAYS TRIGGER trg_reservation_discharge_joins;

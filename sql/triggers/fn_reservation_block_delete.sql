-- fn_reservation_block_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Refuses every hard DELETE on reservation (SOFT-DELETE RULE): bills, payments and reports
--           point to these rows.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_block_delete BEFORE DELETE ON reservation FOR EACH ROW
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   HARD_DELETE_BLOCKED.

CREATE FUNCTION public.fn_reservation_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('reservation %s.%s is a bill with money attached and cannot be deleted; close it with close_bill', OLD.id_business, OLD.id), 'reservation', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_block_delete BEFORE DELETE ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_block_delete();

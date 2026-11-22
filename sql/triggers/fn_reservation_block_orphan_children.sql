-- fn_reservation_block_orphan_children() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Second guard against deleting a bill (kept separate, so disabling one trigger does not disable
--           both): refuses when any line or money row points to it.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_block_orphan_children BEFORE DELETE ON reservation FOR EACH ROW
-- TABLES:   reservation_transaction, reservation_order (read)
-- LOCKS:    none
-- ERRORS:   HARD_DELETE_BLOCKED.

CREATE FUNCTION public.fn_reservation_block_orphan_children()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.reservation_transaction WHERE id_business = OLD.id_business AND id_reservation = OLD.id)
  OR EXISTS (SELECT 1 FROM public.reservation_order WHERE id_business = OLD.id_business AND id_reservation = OLD.id) THEN
    PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
      pg_catalog.format('reservation %s.%s has dependent rows and cannot be deleted', OLD.id_business, OLD.id), 'reservation', OLD.id);
  END IF;
  RETURN OLD;
END
$$;
ALTER FUNCTION public.fn_reservation_block_orphan_children() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_block_orphan_children() FROM PUBLIC;

CREATE TRIGGER trg_reservation_block_orphan_children BEFORE DELETE ON public.reservation
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_block_orphan_children();

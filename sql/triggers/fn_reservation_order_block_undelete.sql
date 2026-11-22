-- fn_reservation_order_block_undelete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  A cancelled line never changes again: not un-cancelled, and "put back" never turns into
--           "wasted" afterwards (no stock would move).
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_block_undelete BEFORE UPDATE ON reservation_order FOR EACH ROW WHEN a
--           cancelled line's cancel fields change
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   LINE_ALREADY_CANCELLED.

CREATE FUNCTION public.fn_reservation_order_block_undelete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('LINE_ALREADY_CANCELLED',
    pg_catalog.format('order line %s.%s is already cancelled and cannot change', NEW.id_business, NEW.id), 'reservation_order', NEW.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_block_undelete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_block_undelete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_block_undelete BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name) AND (OLD.is_deleted AND (NEW.is_deleted = false OR NEW.is_wasted IS DISTINCT FROM OLD.is_wasted
                     OR NEW.deleted_by_staff IS DISTINCT FROM OLD.deleted_by_staff OR NEW.deleted_at IS DISTINCT FROM OLD.deleted_at))
 ) EXECUTE FUNCTION public.fn_reservation_order_block_undelete();

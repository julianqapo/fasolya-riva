-- fn_reservation_order_block_delete() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  Refuses every hard DELETE on reservation_order (SOFT-DELETE RULE): bills, payments and reports
--           point to these rows.
-- KIND:     GUARD
-- ATTACHED: trg_reservation_order_block_delete BEFORE DELETE ON reservation_order FOR EACH ROW
-- TABLES:   none
-- LOCKS:    none
-- ERRORS:   HARD_DELETE_BLOCKED.

CREATE FUNCTION public.fn_reservation_order_block_delete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.fn_raise('HARD_DELETE_BLOCKED',
    pg_catalog.format('reservation_order %s.%s cannot be hard-deleted; cancel it with cancel_order_line', OLD.id_business, OLD.id), 'reservation_order', OLD.id);
  RETURN NULL;
END
$$;
ALTER FUNCTION public.fn_reservation_order_block_delete() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_block_delete() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_block_delete BEFORE DELETE ON public.reservation_order
  FOR EACH ROW WHEN (pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
  EXECUTE FUNCTION public.fn_reservation_order_block_delete();

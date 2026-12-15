-- fn_reservation_order_cancel_ticket() RETURNS trigger
--
-- RUNS ON:  both
-- PURPOSE:  CANCEL TICKET RULE (0337): a line cancelled after its ticket printed, on a bill still open, waits for a
--           "cancelled" ticket (is_cancel_printed := false) when a printer of its section prints cancellations
--           (printer.print_cancelled, the business's one switch on the Printers page). The print worker prints it on those
--           printers (fn_print_jobs: cancel_ticket) and mark_lines_printed sets it true again.
--           Why: the kitchen cooks what its ticket says; a dish cancelled after the ticket printed was cooked and wasted.
--           Example: table 5 cancels the grill a minute after Send; the kitchen printer prints "Cancelled: 1 × Grill".
--           Nothing waits for: a line cancelled before it printed (the kitchen never saw it), a split child (its parent's
--           ticket carries it), a line of a closed bill (a return after paying: the food was already served), or a
--           section none of whose printers prints cancellations (the switch was off at that moment: turning it on later
--           never prints old cancellations).
-- KIND:     COMPUTE
-- ATTACHED: trg_reservation_order_cancel_ticket BEFORE UPDATE ON reservation_order FOR EACH ROW
--           WHEN (not a sync push, and OLD.is_deleted = false AND NEW.is_deleted = true)
-- TABLES:   reservation (read: is_discharged), menu_printer and printer (read)
-- LOCKS:    none of its own: every function that cancels a line holds the bill FOR UPDATE (cancel_order_line,
--           cancel_online_order, return_items), and fn_reservation_order_soft_delete locks it too
-- ERRORS:   none

CREATE FUNCTION public.fn_reservation_order_cancel_ticket()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF OLD.is_printed AND NEW.parent_order_id IS NULL
     AND NOT (SELECT r.is_discharged FROM public.reservation r WHERE r.id_business = NEW.id_business AND r.id = NEW.id_reservation)
     AND EXISTS (SELECT 1 FROM public.menu_printer mp JOIN public.printer p ON p.id_business = mp.id_business AND p.id = mp.id_printer
                  WHERE mp.id_business = NEW.id_business AND mp.id_menu = NEW.id_menu AND p.print_cancelled) THEN
    NEW.is_cancel_printed := false;
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_reservation_order_cancel_ticket() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_reservation_order_cancel_ticket() FROM PUBLIC;

CREATE TRIGGER trg_reservation_order_cancel_ticket BEFORE UPDATE ON public.reservation_order
  FOR EACH ROW WHEN ((pg_catalog.current_setting('app.sync_push', true) IS DISTINCT FROM 'on' OR CURRENT_USER <> 'fasolya_sync_apply'::name)
                     AND (OLD.is_deleted = false AND NEW.is_deleted = true))
  EXECUTE FUNCTION public.fn_reservation_order_cancel_ticket();

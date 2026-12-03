-- 0209_printer_sync_enqueue
--
-- RUNS ON: local
-- WHAT:    The sync trigger on printer (0208): on the shop PC every change to a printer also adds its sync_queue row.
-- WHY:     printer is a synced table (PRINTER RULE). Without it the name and paper staff set in the shop would never reach the
--          cloud, and a new PC would find the printers without their names.
-- MATCHES: sql/triggers/fn_sync_enqueue.sql, sql/tables/printer.sql
CREATE TRIGGER a_sync_enqueue AFTER INSERT OR UPDATE OR DELETE ON public.printer
  FOR EACH ROW EXECUTE FUNCTION public.fn_sync_enqueue();

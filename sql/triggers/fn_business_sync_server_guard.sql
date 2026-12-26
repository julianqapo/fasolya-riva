-- fn_business_sync_server_guard() RETURNS trigger
--
-- RUNS ON:  both (it acts on the cloud copy only)
-- PURPOSE:  SERVER APPROVAL RULE in the table (DATABASE IS THE GATE RULE): on the cloud, the business's active local
--           server (business_sync.id_local_server) changes only to the PC that was waiting for approval
--           (OLD.pending_local_server), or to none (go_back_to_cloud, disconnect_local_server), whichever function tries.
--           Why: approving a PC switches the current one off for good. Without it, a future function that forgot the
--           waiting step could make any PC the server. The local copy is filled by the LOCAL START download and has no
--           waiting PC, so it is not checked there (the cloud is recognised by its cloud-only table
--           reservation_order_pending, as fn_customer_login does).
-- KIND:     GUARD
-- ATTACHED: trg_business_sync_server_guard BEFORE UPDATE OF id_local_server ON business_sync FOR EACH ROW
--           WHEN the active server changes
-- TABLES:   none (the row itself)
-- LOCKS:    none (every writer holds the business lock)
-- ERRORS:   SERVER_NOT_PENDING.

CREATE FUNCTION public.fn_business_sync_server_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF pg_catalog.to_regclass('public.reservation_order_pending') IS NOT NULL AND NEW.id_local_server IS NOT NULL
     AND NEW.id_local_server IS DISTINCT FROM OLD.pending_local_server THEN
    PERFORM public.fn_raise('SERVER_NOT_PENDING', pg_catalog.format('business %s: only the PC waiting for approval can become the server',
      NEW.id_business), 'business_sync', NEW.id_business);
  END IF;
  RETURN NEW;
END
$$;
ALTER FUNCTION public.fn_business_sync_server_guard() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_business_sync_server_guard() FROM PUBLIC;

CREATE TRIGGER trg_business_sync_server_guard BEFORE UPDATE OF id_local_server ON public.business_sync
  FOR EACH ROW WHEN (OLD.id_local_server IS DISTINCT FROM NEW.id_local_server)
  EXECUTE FUNCTION public.fn_business_sync_server_guard();

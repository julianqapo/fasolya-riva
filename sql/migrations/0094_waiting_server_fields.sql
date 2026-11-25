-- 0094_waiting_server_fields
--
-- RUNS ON: both
-- WHAT:    SERVER APPROVAL RULE, the table part. business_sync gets pending_local_server, pending_requested_by and
--          pending_requested_at: the one PC waiting for the owner's approval, who asked and when. A CHECK keeps the three
--          together and the waiting PC never the active one; a two-column foreign key points to the staff member (both
--          NOT VALID: SAFE CONSTRAINT RULE; every row has them NULL). The new trigger trg_business_sync_server_guard lets
--          the cloud's active server change only to the waiting PC, or to none. The columns exist on both servers (the
--          table does), but only the cloud copy is ever filled.
-- WHY:     approving a PC switches the current one off for good, and only the owner could start it. Now any staff
--          member can ask from the new PC, which only waits; the restaurant keeps working until the owner approves.
--          Example: Ali connects his laptop at home; it waits, Riva sees "Ali asked at 21:40" and rejects it.
-- MATCHES: sql/tables/business_sync.sql; sql/triggers/fn_business_sync_server_guard.sql; sql/RULES.md SERVER APPROVAL RULE

ALTER TABLE public.business_sync ADD COLUMN pending_local_server uuid NULL;
ALTER TABLE public.business_sync ADD COLUMN pending_requested_by bigint NULL;
ALTER TABLE public.business_sync ADD COLUMN pending_requested_at timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_pending_check CHECK (
    (pending_local_server IS NULL) = (pending_requested_by IS NULL)
    AND (pending_local_server IS NULL) = (pending_requested_at IS NULL)
    AND (pending_local_server IS NULL OR pending_local_server IS DISTINCT FROM id_local_server)) NOT VALID;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_pending_staff_fkey FOREIGN KEY (id_business, pending_requested_by)
    REFERENCES public.staff (id_business, id) NOT VALID;

-- triggers/fn_business_sync_server_guard.sql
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

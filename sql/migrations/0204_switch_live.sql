-- 0204_switch_live
--
-- RUNS ON: cloud
-- WHAT:    business_sync joins the live tables (REALTIME RULE), and the business's active shop PC may read two of its columns:
--          id_business and switch_requested_to. Nobody else reads the table, and the PC reads no other column.
-- WHY:     the shop PC learns at once that the owner tapped "Switch to the shop PC" (owner, 2026-12-02). Before, a PC that
--          only prints for a cloud business asked the cloud every 15 seconds for years. Example: Adam's PC asked 173,000 times
--          a month for a tap he makes once.
-- SAFE:    a read policy, a two-column read grant and the publication; no row is written. pos_reset_hash and the rest stay
--          unreadable: no login holds a right on them.
-- MATCHES: sql/tables/business_sync.sql (RULES), sql/RULES.md REALTIME RULE, SWITCH FROM CLOUD TO HYBRID step 1

GRANT SELECT (id_business, switch_requested_to) ON public.business_sync TO authenticated;
CREATE POLICY business_sync_server_read ON public.business_sync FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_server_business()));
ALTER PUBLICATION supabase_realtime ADD TABLE public.business_sync;

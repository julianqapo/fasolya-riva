-- 0212_one_business_per_shop_pc
--
-- RUNS ON: both
-- WHAT:    business_sync.id_local_server is unique: one shop PC is the active server of at most one business.
-- WHY:     From 0213 on the cloud finds a shop PC's business by the PC alone (SHOP PC SECRET RULE), so two businesses with the
--          same PC would leave it guessing. Example: a PC that Riva and Adam both approved would be told it is Riva's today
--          and Adam's tomorrow, and print Adam's orders in Riva's kitchen.
-- SAFE:    Every PC made its own random id until now, so no two businesses share one; should two do, only the one approved last
--          keeps it (the other approves its PC again). A shop PC's own database holds one business. The table does not sync.
-- MATCHES: sql/tables/business_sync.sql
UPDATE public.business_sync s SET id_local_server = NULL
 WHERE EXISTS (SELECT 1 FROM public.business_sync o WHERE o.id_local_server = s.id_local_server AND o.id_business <> s.id_business
   AND (COALESCE(o.server_approved_at, '-infinity'), o.id_business) > (COALESCE(s.server_approved_at, '-infinity'), s.id_business));
CREATE UNIQUE INDEX business_sync_id_local_server_key ON public.business_sync (id_local_server);

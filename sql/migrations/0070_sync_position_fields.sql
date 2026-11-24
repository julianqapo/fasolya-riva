-- 0070_sync_position_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets last_applied_queue_id (cloud copy: the highest queue id of the active server the cloud has
--          applied) and last_cleaned_queue_id (local copy: the highest queue id the cleanup deleted), and a CHECK that
--          both are 0 or more (NOT VALID, SAFE CONSTRAINT RULE; the new columns are empty, so no row breaks it).
-- WHY:     SYNC POSITION RULE: a cloud restored to an earlier time loses rows the local server already marked sent, and
--          nothing sent them again. Example: the cloud is restored to 18:00; Riva's 18:00-21:00 sales stay missing on the
--          cloud forever. With the cloud's position saved with its data, the local server sees the cloud is back at
--          3,200 while it sent up to 5,000, and sends 3,201-5,000 again.
--          Both servers: business_sync exists on both (each copy uses one of the two columns, like the other fields).
-- MATCHES: sql/tables/business_sync.sql, sql/RULES.md SYNC POSITION RULE

ALTER TABLE public.business_sync ADD COLUMN last_applied_queue_id bigint NULL;
ALTER TABLE public.business_sync ADD COLUMN last_cleaned_queue_id bigint NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_queue_ids_check CHECK (
  (last_applied_queue_id IS NULL OR last_applied_queue_id >= 0)
  AND (last_cleaned_queue_id IS NULL OR last_cleaned_queue_id >= 0)) NOT VALID;

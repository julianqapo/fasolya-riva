-- 0047_owner_actions_recorded_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets server_approved_at and switch_requested_at (both NULL until used).
-- WHY:     Owner security actions must leave a record (attack plan round 2, G3). In cloud mode the functions also write a
--          Log row (0048); a hybrid business's Log on the cloud is read-only (SYNC LOCK GUARD), so these fields are the
--          record there. Example: someone with the owner's phone pairs their own laptop as the server at 02:00; the shop PC
--          is switched off and nothing said when. Additive only; the table exists on both servers (WHERE EACH TABLE
--          EXISTS), and only the cloud functions write the fields.
-- MATCHES: sql/tables/business_sync.sql

ALTER TABLE public.business_sync ADD COLUMN server_approved_at timestamptz NULL;
ALTER TABLE public.business_sync ADD COLUMN switch_requested_at timestamptz NULL;

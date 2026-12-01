-- 0173_owner_pos_reset_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets pos_reset_hash and pos_reset_at (OWNER PASSWORD FROM THE CLOUD RULE): on the cloud copy, the
--          owner's new shop PC password (a bcrypt hash) waiting for the shop PC and when it was asked; on the local copy,
--          the request the PC last applied. One CHECK (NOT VALID: SAFE CONSTRAINT RULE; every existing row has them NULL).
--          The table exists on both servers and is one file, so the columns are added on both.
-- WHY:     In hybrid the shop PC accepts only the username and password and the cloud copy is read only, so an owner who
--          forgot that password could not get in anywhere. Example: Riva forgets it at home; she sets a new one on the
--          cloud with her email code, and the shop PC takes it within 30 seconds.
-- MATCHES: sql/tables/business_sync.sql
ALTER TABLE public.business_sync ADD COLUMN pos_reset_hash text NULL, ADD COLUMN pos_reset_at timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_pos_reset_check CHECK (
    pos_reset_hash IS NULL OR (pos_reset_at IS NOT NULL AND pos_reset_hash ~ '^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$')) NOT VALID;

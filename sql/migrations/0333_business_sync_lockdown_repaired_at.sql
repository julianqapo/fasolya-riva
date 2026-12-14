-- 0333_business_sync_lockdown_repaired_at
--
-- RUNS ON: both
-- WHAT:    business_sync gets lockdown_repaired_at (timestamptz, nullable): when the move back to the cloud's repair was queued.
-- WHY:     The shop PC kept "already repaired" only in its memory; a restart in the middle of a move whose copies still
--          differed repaired the same tables a second time, with the restaurant locked meanwhile (the audit's 14, owner
--          2026-12-14). Only the shop PC's copy uses it (0334); the cloud's stays NULL, the table being the same on both.
-- SAFE:    A nullable column; no row changes.
-- MATCHES: sql/tables/business_sync.sql
-- TESTS:   sql_test/70_sync.sql (the move's repair marked, counted only for its own lock, cleared by every unlock)

ALTER TABLE public.business_sync ADD COLUMN lockdown_repaired_at timestamptz NULL;

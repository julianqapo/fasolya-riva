-- 0376_shop_pc_version_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets the version of our program the active shop PC runs (server_version, x.y.z) and when it last
--          said so (server_version_at), with one CHECK (NOT VALID: SAFE CONSTRAINT RULE; every existing row has them NULL).
--          The table exists on both servers and is one file, so the columns are added on both; only the cloud copy uses
--          them (report_server_version, 0377).
-- WHY:     Owner, 2026-12-20: the admin app shows which shops run which version. Example: release 1.9 fixes a security
--          hole; the admin sees three shops still on 1.8 and calls them to tap "Update now".
-- SAFE:    Two empty columns and a check every existing row passes; nothing reads them yet but the admin app to come.
-- MATCHES: sql/tables/business_sync.sql
-- TESTS:   sql_test/attack/117_admin_tables.sql
ALTER TABLE public.business_sync
  ADD COLUMN server_version    varchar(20) NULL,
  ADD COLUMN server_version_at timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_version_check CHECK ((server_version IS NULL) = (server_version_at IS NULL)
    AND (server_version IS NULL OR server_version ~ '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$')) NOT VALID;

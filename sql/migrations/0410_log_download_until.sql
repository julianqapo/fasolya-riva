-- 0410_log_download_until
--
-- RUNS ON: both
-- WHAT:    business_sync gets log_download_until (bigint, nullable) with CHECK (log_download_until IS NULL OR
--          log_download_until >= 0) NOT VALID (SAFE CONSTRAINT RULE; every existing row has NULL), plus a column
--          comment explaining why it exists. The table exists on both servers and is one file, so the column is
--          added on both; only the local copy writes and reads it (LOCAL START RULE step 5).
-- WHY:     Before this, the shop PC read the live cloud MAX(log.id) when starting or retrying the background
--          download of old Log rows. As soon as any new local Log row synced up to the cloud, the cloud's
--          MAX(log.id) rose past the old history to include that new local row. On local, MAX(id) <= log_max_id
--          then matched the new local row, so downloadLog saw 0 rows to copy and marked is_log_download_done = true
--          while old Log history was still missing. Saving the cloud's pre-hybrid log_max_id in log_download_until
--          during the first copy fixes the target so retries and restarts always finish copying old history up to
--          that exact id, then clear it to NULL.
-- SAFE:    One nullable column (NULL on existing rows), a NOT VALID check every existing row passes, and a column
--          comment. Cloud column grants on business_sync only allow (id_business, switch_requested_to), so logins
--          cannot read it.
-- MATCHES: sql/tables/business_sync.sql
-- TESTS:   sql_test/attack/44_download.sql
ALTER TABLE public.business_sync
  ADD COLUMN log_download_until bigint NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_log_download_until_check
  CHECK (log_download_until IS NULL OR log_download_until >= 0) NOT VALID;
COMMENT ON COLUMN public.business_sync.log_download_until IS
  'Local only: the highest cloud log.id when this shop PC started its first copy. Background log download copies old cloud logs up to this id so newly synced local logs never make it skip missing history; cleared to NULL when is_log_download_done becomes true.';

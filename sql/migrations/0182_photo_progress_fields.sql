-- 0182_photo_progress_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets the shop PC's photo progress (photos_fetched, photos_to_fetch, photos_sent, photos_to_send,
--          photos_reported_at), with one CHECK (NOT VALID: SAFE CONSTRAINT RULE; every existing row has them NULL). The
--          table exists on both servers and is one file, so the columns are added on both; only the cloud copy uses them.
-- WHY:     Owner, 2026-12-01: the business works as soon as its tables are copied, and the photos follow with their own
--          progress bar and the time left. Example: Riva switches to her shop PC with 300 dish photos; orders start once
--          the tables are in, and her card shows "Photos: 120 of 300, about 1 min left".
-- MATCHES: sql/tables/business_sync.sql
ALTER TABLE public.business_sync
  ADD COLUMN photos_fetched     integer     NULL,
  ADD COLUMN photos_to_fetch    integer     NULL,
  ADD COLUMN photos_sent        integer     NULL,
  ADD COLUMN photos_to_send     integer     NULL,
  ADD COLUMN photos_reported_at timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_photo_report_check CHECK (
    (photos_reported_at IS NULL) = (photos_fetched IS NULL) AND (photos_reported_at IS NULL) = (photos_to_fetch IS NULL)
    AND (photos_reported_at IS NULL) = (photos_sent IS NULL) AND (photos_reported_at IS NULL) = (photos_to_send IS NULL)
    AND (photos_reported_at IS NULL OR (photos_fetched BETWEEN 0 AND photos_to_fetch AND photos_sent BETWEEN 0 AND photos_to_send))) NOT VALID;

-- 0163_shop_pc_report_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets last_synced_at, the copy's progress (copy_rows, copy_total, copy_reported_at) and the shop
--          PC's waiting changes (unsent_count, unsent_reported_at), with one CHECK (NOT VALID: SAFE CONSTRAINT RULE; every
--          existing row has them NULL). The table exists on both servers and is one file, so the columns are added on
--          both; only the cloud copy uses them.
-- WHY:     The owner's Shop PC card on the cloud showed only "Switching…" and "The shop PC": no percentage during the copy,
--          and no sign whether the shop's changes still reached the cloud. Example: the shop's internet is down since
--          yesterday and the owner believes the cloud copy is current.
-- MATCHES: sql/tables/business_sync.sql
ALTER TABLE public.business_sync
  ADD COLUMN last_synced_at     timestamptz NULL,
  ADD COLUMN copy_rows          bigint      NULL,
  ADD COLUMN copy_total         bigint      NULL,
  ADD COLUMN copy_reported_at   timestamptz NULL,
  ADD COLUMN unsent_count       integer     NULL,
  ADD COLUMN unsent_reported_at timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_report_check CHECK (
    (copy_rows IS NULL) = (copy_total IS NULL) AND (copy_rows IS NULL) = (copy_reported_at IS NULL)
    AND (copy_rows IS NULL OR (copy_rows >= 0 AND copy_rows <= copy_total))
    AND (unsent_count IS NULL) = (unsent_reported_at IS NULL) AND (unsent_count IS NULL OR unsent_count >= 0)) NOT VALID;

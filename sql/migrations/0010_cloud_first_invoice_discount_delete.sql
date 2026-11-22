-- 0010_cloud_first_invoice_discount_delete
--
-- RUNS ON: both
-- WHAT:    business.sync_type now defaults to 'cloud', and the function owner may delete an
--          invoice's discount.
-- WHY:     CLOUD FIRST RULE (owner's decision 2026-11-22): every business starts in cloud mode and
--          switches to hybrid later; a business created as hybrid could not be set up on the cloud,
--          whose copy of a hybrid business is read-only. invoice_discount joined the SOFT-DELETE
--          RULE's "may be hard-deleted" list (owner's decision 2026-11-22).
-- MATCHES: sql/tables/business.sql, sql/tables/invoice_discount.sql

ALTER TABLE public.business ALTER COLUMN sync_type SET DEFAULT 'cloud';
GRANT DELETE ON public.invoice_discount TO fasolya_api;

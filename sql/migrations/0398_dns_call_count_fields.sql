-- 0398_dns_call_count_fields
--
-- RUNS ON: both
-- WHAT:    business_sync gets dns_calls (how many times the active shop PC asked for its DNS records in the current hour)
--          and dns_calls_since (when that hour began), with one CHECK: at most 60, and a count only with its hour (NOT
--          VALID: SAFE CONSTRAINT RULE; every existing row has 0 and NULL). The table exists on both servers and is one
--          file, so the columns are added on both; only the cloud copy uses them (server_dns_name, 0399).
-- WHY:     Review, 2026-12-22 (DNS CALL LIMIT RULE): every shop's DNS records are written with one key, which the provider
--          limits (1,200 requests in 5 minutes), and nothing counted a shop PC's calls. Example: one approved PC asks in a
--          loop; the key is used up, and Riva's PC, whose address changed after a power cut, cannot point its name to the
--          new address, so no tablet finds it.
-- SAFE:    Two new columns (0 and empty) and a check every existing row passes; nothing reads them until 0399.
-- MATCHES: sql/tables/business_sync.sql
-- TESTS:   sql_test/attack/50_server_dns_name.sql
ALTER TABLE public.business_sync
  ADD COLUMN dns_calls       integer     NOT NULL DEFAULT 0,
  ADD COLUMN dns_calls_since timestamptz NULL;
ALTER TABLE public.business_sync ADD CONSTRAINT business_sync_dns_calls_check
  CHECK (dns_calls BETWEEN 0 AND 60 AND (dns_calls = 0 OR dns_calls_since IS NOT NULL)) NOT VALID;

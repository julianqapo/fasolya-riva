-- 0392_business_email_is_real
--
-- RUNS ON: both
-- WHAT:    business: CHECK the email is never the stand-in address of a Face ID account (<random>@passkey.fasolya.com;
--          business_email_real_check, NOT VALID), as the customer table has since 0288. The functions refuse it first (0393).
-- WHY:     Security review, 2026-12-22: Supabase marks the stand-in as confirmed, and sign-up asked only for a confirmed email,
--          so an account with no mailbox could own a business. Example: a script signs up with Face ID 30 times an hour and
--          takes 30 link names for businesses whose owner nobody can ever write to; Riva cannot have "riva".
-- SAFE:    Added NOT VALID (SAFE CONSTRAINT RULE). Nothing to repair: no saved business has such an email (counted on the
--          production and development databases, 2026-12-22), and a shop PC holds only its own business, copied from the
--          cloud. business is not synced, so no shop's sync can stop on it.
-- MATCHES: sql/tables/business.sql; sql/RULES.md BUSINESS REGISTRATION RULE step 0, PASSKEY SIGN-UP RULE point 4
-- TESTS:   sql_test/attack/126_business_has_a_mailbox.sql

ALTER TABLE public.business ADD CONSTRAINT business_email_real_check
  CHECK (pg_catalog.lower(email) NOT LIKE '%@passkey.fasolya.com') NOT VALID;

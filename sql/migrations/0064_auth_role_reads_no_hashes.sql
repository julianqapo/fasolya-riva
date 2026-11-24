-- 0064_auth_role_reads_no_hashes
--
-- RUNS ON: cloud
-- WHAT:    supabase_auth_admin (the database role Supabase's login service runs as) loses its read rights on business and
--          staff. It keeps USAGE on public and EXECUTE on custom_access_token_hook, which is all the hook needs: the hook
--          is SECURITY DEFINER and reads both tables as its owner, fasolya_api.
-- WHY:     PASSWORD HASH RULE: only the functions read password_hash. 0021 also gave supabase_auth_admin SELECT on all of
--          staff, password_hash included, which nothing used. Example: if Supabase's login service were ever broken into
--          or misconfigured, whoever controlled it could read every business's staff password hashes and guess the
--          weak ones offline, with no try limit (LOGIN TRY LIMIT RULE only limits logins through check_staff_password).
-- MATCHES: sql/rpc/custom_access_token_hook.sql (ACCESS), sql/RULES.md PASSWORD HASH RULE

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'supabase_auth_admin') THEN
    EXECUTE 'REVOKE SELECT ON public.business, public.staff FROM supabase_auth_admin';
  END IF;
END $$;
